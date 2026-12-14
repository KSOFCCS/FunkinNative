#include "AL/al.h"
#include "AL/alc.h"

#include "OrbisLog.h"

#include <pthread.h>

#include <algorithm>
#include <atomic>
#include <cfloat>
#include <cmath>
#include <cstring>
#include <strings.h>
#include <mutex>
#include <unordered_map>
#include <vector>

#ifndef AL_API_NOEXCEPT
#define AL_API_NOEXCEPT
#endif
#ifndef ALC_API_NOEXCEPT
#define ALC_API_NOEXCEPT
#endif
#ifndef AL_FORMAT_MONO_FLOAT32
#define AL_FORMAT_MONO_FLOAT32 0x10010
#endif
#ifndef AL_FORMAT_STEREO_FLOAT32
#define AL_FORMAT_STEREO_FLOAT32 0x10011
#endif
#ifndef ALC_ALL_DEVICES_SPECIFIER
#define ALC_ALL_DEVICES_SPECIFIER 0x1013
#endif
#ifndef ALC_DEFAULT_ALL_DEVICES_SPECIFIER
#define ALC_DEFAULT_ALL_DEVICES_SPECIFIER 0x1012
#endif
#ifndef ALC_MONO_SOURCES
#define ALC_MONO_SOURCES 0x1010
#endif
#ifndef ALC_STEREO_SOURCES
#define ALC_STEREO_SOURCES 0x1011
#endif

extern "C"
{
	int sceAudioOutInit(void);
	int sceAudioOutOpen(int userId, int type, int index, unsigned int length, unsigned int frequency, unsigned int format);
	int sceAudioOutOutput(int handle, const void *data);
	int sceAudioOutClose(int handle);
}

namespace lime
{
	namespace orbis
	{
		namespace audio
		{
			static const int kRate = 48000;
			static const int kFrames = 256;
			static const int kUserSystem = 255;
			static const int kPortMain = 0;
			static const int kFormatS16Stereo = 1;

			struct Buffer
			{
				int channels = 1;
				int bits = 16;
				int frequency = kRate;
				int frames = 0;
				int bytes = 0;
				std::vector<int16_t> samples;
			};

			struct Source
			{
				ALenum state = AL_INITIAL;
				ALenum type = AL_UNDETERMINED;
				float gain = 1.0f;
				float minGain = 0.0f;
				float maxGain = 1.0f;
				float pitch = 1.0f;
				float position[3] = { 0.0f, 0.0f, 0.0f };
				float velocity[3] = { 0.0f, 0.0f, 0.0f };
				float direction[3] = { 0.0f, 0.0f, 0.0f };
				float referenceDistance = 1.0f;
				float rolloff = 1.0f;
				float maxDistance = FLT_MAX;
				float coneInner = 360.0f;
				float coneOuter = 360.0f;
				float coneOuterGain = 0.0f;
				bool looping = false;
				bool relative = false;
				std::vector<ALuint> queue;
				size_t current = 0;
				double frame = 0.0;
				double pendingOffset = -1.0;
			};

			struct Listener
			{
				float gain = 1.0f;
				float position[3] = { 0.0f, 0.0f, 0.0f };
				float velocity[3] = { 0.0f, 0.0f, 0.0f };
				float orientation[6] = { 0.0f, 0.0f, -1.0f, 0.0f, 1.0f, 0.0f };
			};

			struct State
			{
				std::recursive_mutex mutex;
				std::unordered_map<ALuint, Buffer> buffers;
				std::unordered_map<ALuint, Source> sources;
				Listener listener;
				ALuint nextId = 1;
				ALenum error = AL_NO_ERROR;
				ALCenum alcError = ALC_NO_ERROR;
				ALenum distanceModel = AL_INVERSE_DISTANCE_CLAMPED;
				float dopplerFactor = 1.0f;
				float dopplerVelocity = 1.0f;
				float speedOfSound = 343.3f;
				bool suspended = false;
				int port = -1;
				pthread_t thread;
				std::atomic<bool> running { false };
				uint64_t mixedFrames = 0;
				int underruns = 0;
			};

			static State &S()
			{
				static State state;
				return state;
			}

			struct Device
			{
				int magic = 0x4F524244;
			};

			struct Context
			{
				Device *device = nullptr;
			};

			static Device g_device;
			static Context g_context;
			static Context *g_current = nullptr;
			static bool g_deviceOpen = false;
			static bool g_contextCreated = false;

			static void SetError(ALenum error)
			{
				if (S().error == AL_NO_ERROR)
					S().error = error;
			}

			static Buffer *FindBuffer(ALuint id)
			{
				auto it = S().buffers.find(id);
				return it == S().buffers.end() ? nullptr : &it->second;
			}

			static Source *FindSource(ALuint id)
			{
				auto it = S().sources.find(id);
				return it == S().sources.end() ? nullptr : &it->second;
			}

			static double QueueFrames(const Source &source, size_t count)
			{
				double frames = 0.0;
				for (size_t i = 0; i < count && i < source.queue.size(); i++)
					if (Buffer *buffer = FindBuffer(source.queue[i]))
						frames += buffer->frames;
				return frames;
			}

			static double OffsetSeconds(const Source &source)
			{
				if (source.state == AL_INITIAL || source.state == AL_STOPPED)
					return 0.0;
				double seconds = 0.0;
				for (size_t i = 0; i < source.current && i < source.queue.size(); i++)
					if (Buffer *buffer = FindBuffer(source.queue[i]))
						seconds += (double)buffer->frames / buffer->frequency;
				if (source.current < source.queue.size())
					if (Buffer *buffer = FindBuffer(source.queue[source.current]))
						seconds += source.frame / buffer->frequency;
				return seconds;
			}

			static double OffsetFrames(const Source &source)
			{
				if (source.state == AL_INITIAL || source.state == AL_STOPPED)
					return 0.0;
				return QueueFrames(source, source.current) + source.frame;
			}

			static void Seek(Source &source, ALenum unit, double value)
			{
				size_t index = 0;
				double remaining = value < 0.0 ? 0.0 : value;
				while (index < source.queue.size())
				{
					Buffer *buffer = FindBuffer(source.queue[index]);
					if (!buffer)
					{
						index++;
						continue;
					}
					double length = buffer->frames;
					double asUnit = unit == AL_SEC_OFFSET ? length / buffer->frequency
					              : unit == AL_BYTE_OFFSET ? (double)buffer->bytes
					              : length;
					if (remaining < asUnit)
					{
						double frame = unit == AL_SEC_OFFSET ? remaining * buffer->frequency
						             : unit == AL_BYTE_OFFSET ? remaining / std::max(1, buffer->bytes / std::max(1, buffer->frames))
						             : remaining;
						source.current = index;
						source.frame = frame;
						return;
					}
					remaining -= asUnit;
					index++;
				}
				source.current = source.queue.size();
				source.frame = 0.0;
			}

			static void Rewind(Source &source)
			{
				source.current = 0;
				source.frame = 0.0;
			}

			static bool BufferInUse(ALuint id)
			{
				for (auto &entry : S().sources)
					for (ALuint queued : entry.second.queue)
						if (queued == id)
							return true;
				return false;
			}

			static inline float SampleAt(const Buffer &buffer, int frame, int channel)
			{
				return buffer.samples[(size_t)frame * buffer.channels + (buffer.channels == 1 ? 0 : channel)] * (1.0f / 32768.0f);
			}

			static void Gains(const Source &source, const Buffer &buffer, float &left, float &right)
			{
				float gain = std::min(std::max(source.gain, source.minGain), source.maxGain) * S().listener.gain;
				left = right = gain;
				if (buffer.channels != 1)
					return;

				float dx = source.position[0], dy = source.position[1], dz = source.position[2];
				if (!source.relative)
				{
					dx -= S().listener.position[0];
					dy -= S().listener.position[1];
					dz -= S().listener.position[2];
				}
				float distance = std::sqrt(dx * dx + dy * dy + dz * dz);
				if (distance <= 0.0001f)
					return;

				if (S().distanceModel != AL_NONE)
				{
					float clamped = std::min(std::max(distance, source.referenceDistance), source.maxDistance);
					float denominator = source.referenceDistance + source.rolloff * (clamped - source.referenceDistance);
					if (denominator > 0.0f)
						gain *= source.referenceDistance / denominator;
				}

				float pan = std::min(std::max(dx / distance, -1.0f), 1.0f);
				left = gain * std::min(1.0f, 1.0f - pan);
				right = gain * std::min(1.0f, 1.0f + pan);
			}

			static void MixSource(Source &source, float *out, int frames)
			{
				int written = 0;
				while (written < frames && source.state == AL_PLAYING)
				{
					if (source.current >= source.queue.size())
					{
						if (source.looping && !source.queue.empty())
						{
							Rewind(source);
							continue;
						}
						source.state = AL_STOPPED;
						source.current = source.queue.size();
						source.frame = 0.0;
						break;
					}

					Buffer *buffer = FindBuffer(source.queue[source.current]);
					if (!buffer || buffer->frames == 0)
					{
						source.current++;
						source.frame = 0.0;
						continue;
					}

					const double step = (double)buffer->frequency / kRate * std::max(0.0001f, source.pitch);
					float left = 0.0f, right = 0.0f;
					Gains(source, *buffer, left, right);

					const Buffer *next = nullptr;
					if (source.current + 1 < source.queue.size())
						next = FindBuffer(source.queue[source.current + 1]);
					else if (source.looping)
						next = FindBuffer(source.queue[0]);

					while (written < frames)
					{
						int index = (int)source.frame;
						if (index >= buffer->frames)
							break;
						float t = (float)(source.frame - index);
						float l0 = SampleAt(*buffer, index, 0);
						float r0 = SampleAt(*buffer, index, 1);
						float l1, r1;
						if (index + 1 < buffer->frames)
						{
							l1 = SampleAt(*buffer, index + 1, 0);
							r1 = SampleAt(*buffer, index + 1, 1);
						}
						else if (next && next->frames > 0)
						{
							l1 = SampleAt(*next, 0, 0);
							r1 = SampleAt(*next, 0, 1);
						}
						else
						{
							l1 = l0;
							r1 = r0;
						}
						out[written * 2] += (l0 + (l1 - l0) * t) * left;
						out[written * 2 + 1] += (r0 + (r1 - r0) * t) * right;
						written++;
						source.frame += step;
					}

					if ((int)source.frame >= buffer->frames)
					{
						double overflow = source.frame - buffer->frames;
						source.current++;
						source.frame = 0.0;
						if (source.current < source.queue.size())
						{
							if (Buffer *following = FindBuffer(source.queue[source.current]))
								source.frame = overflow * following->frequency / buffer->frequency;
						}
						else if (source.looping)
						{
							Rewind(source);
							if (Buffer *first = FindBuffer(source.queue[0]))
								source.frame = overflow * first->frequency / buffer->frequency;
						}
					}
				}
			}

			static void *MixerMain(void *)
			{
				static float mix[kFrames * 2];
				static int16_t output[kFrames * 2];
				ORBIS_INFO("audio: mixer thread started, %d Hz stereo, %d frames per block", kRate, kFrames);

				while (S().running.load())
				{
					std::memset(mix, 0, sizeof(mix));
					{
						std::lock_guard<std::recursive_mutex> lock(S().mutex);
						if (!S().suspended)
						{
							for (auto &entry : S().sources)
								if (entry.second.state == AL_PLAYING)
									MixSource(entry.second, mix, kFrames);
						}
						S().mixedFrames += kFrames;
					}

					for (int i = 0; i < kFrames * 2; i++)
					{
						float value = mix[i] * 32767.0f;
						value = value > 32767.0f ? 32767.0f : (value < -32768.0f ? -32768.0f : value);
						output[i] = (int16_t)value;
					}

					int result = sceAudioOutOutput(S().port, output);
					if (result < 0)
					{
						if (S().underruns++ < 5)
							ORBIS_WARN("audio: sceAudioOutOutput failed 0x%08X", result);
					}
				}

				sceAudioOutOutput(S().port, nullptr);
				ORBIS_INFO("audio: mixer thread stopped after %.1f s of audio", (double)S().mixedFrames / kRate);
				return nullptr;
			}

			static bool StartOutput()
			{
				if (S().running.load())
					return true;

				int result = sceAudioOutInit();
				ORBIS_INFO("audio: sceAudioOutInit 0x%08X", result);
				S().port = sceAudioOutOpen(kUserSystem, kPortMain, 0, kFrames, kRate, kFormatS16Stereo);
				if (S().port < 0)
				{
					ORBIS_ERROR("audio: sceAudioOutOpen failed 0x%08X", S().port);
					return false;
				}
				ORBIS_INFO("audio: output port %d opened", S().port);

				S().running.store(true);
				if (pthread_create(&S().thread, nullptr, MixerMain, nullptr) != 0)
				{
					ORBIS_ERROR("audio: could not start the mixer thread");
					S().running.store(false);
					sceAudioOutClose(S().port);
					S().port = -1;
					return false;
				}
				return true;
			}

			static void StopOutput()
			{
				if (!S().running.load())
					return;
				S().running.store(false);
				pthread_join(S().thread, nullptr);
				sceAudioOutClose(S().port);
				S().port = -1;
			}

			static bool ConvertFormat(ALenum format, int &channels, int &bits)
			{
				switch (format)
				{
					case AL_FORMAT_MONO8: channels = 1; bits = 8; return true;
					case AL_FORMAT_MONO16: channels = 1; bits = 16; return true;
					case AL_FORMAT_STEREO8: channels = 2; bits = 8; return true;
					case AL_FORMAT_STEREO16: channels = 2; bits = 16; return true;
					case AL_FORMAT_MONO_FLOAT32: channels = 1; bits = 32; return true;
					case AL_FORMAT_STEREO_FLOAT32: channels = 2; bits = 32; return true;
					default: return false;
				}
			}
		}
	}
}

using namespace lime::orbis::audio;

#define LOCK std::lock_guard<std::recursive_mutex> orbisAudioLock(S().mutex)

extern "C"
{

	/* ---- context state ---- */

	AL_API void AL_APIENTRY alEnable(ALenum) AL_API_NOEXCEPT { LOCK; SetError(AL_INVALID_ENUM); }
	AL_API void AL_APIENTRY alDisable(ALenum) AL_API_NOEXCEPT { LOCK; SetError(AL_INVALID_ENUM); }
	AL_API ALboolean AL_APIENTRY alIsEnabled(ALenum) AL_API_NOEXCEPT { LOCK; SetError(AL_INVALID_ENUM); return AL_FALSE; }

	AL_API void AL_APIENTRY alDopplerFactor(ALfloat value) AL_API_NOEXCEPT { LOCK; if (value < 0.0f) SetError(AL_INVALID_VALUE); else S().dopplerFactor = value; }
	AL_API void AL_APIENTRY alDopplerVelocity(ALfloat value) AL_API_NOEXCEPT { LOCK; if (value <= 0.0f) SetError(AL_INVALID_VALUE); else S().dopplerVelocity = value; }
	AL_API void AL_APIENTRY alSpeedOfSound(ALfloat value) AL_API_NOEXCEPT { LOCK; if (value <= 0.0f) SetError(AL_INVALID_VALUE); else S().speedOfSound = value; }
	AL_API void AL_APIENTRY alDistanceModel(ALenum value) AL_API_NOEXCEPT
	{
		LOCK;
		switch (value)
		{
			case AL_NONE: case AL_INVERSE_DISTANCE: case AL_INVERSE_DISTANCE_CLAMPED: case AL_LINEAR_DISTANCE:
			case AL_LINEAR_DISTANCE_CLAMPED: case AL_EXPONENT_DISTANCE: case AL_EXPONENT_DISTANCE_CLAMPED:
				S().distanceModel = value;
				break;
			default:
				SetError(AL_INVALID_VALUE);
		}
	}

	AL_API const ALchar *AL_APIENTRY alGetString(ALenum param) AL_API_NOEXCEPT
	{
		LOCK;
		switch (param)
		{
			case AL_VENDOR: return "Funkin' Native";
			case AL_VERSION: return "1.1 OrbisAL";
			case AL_RENDERER: return "OrbisAL software mixer (sceAudioOut)";
			case AL_EXTENSIONS: return "AL_EXT_FLOAT32";
			case AL_NO_ERROR: return "No Error";
			case AL_INVALID_NAME: return "Invalid Name";
			case AL_INVALID_ENUM: return "Invalid Enum";
			case AL_INVALID_VALUE: return "Invalid Value";
			case AL_INVALID_OPERATION: return "Invalid Operation";
			case AL_OUT_OF_MEMORY: return "Out of Memory";
			default: SetError(AL_INVALID_ENUM); return nullptr;
		}
	}

	static ALdouble StateValue(ALenum param, bool &ok)
	{
		ok = true;
		switch (param)
		{
			case AL_DOPPLER_FACTOR: return S().dopplerFactor;
			case AL_DOPPLER_VELOCITY: return S().dopplerVelocity;
			case AL_SPEED_OF_SOUND: return S().speedOfSound;
			case AL_DISTANCE_MODEL: return S().distanceModel;
			default: ok = false; return 0.0;
		}
	}

	AL_API void AL_APIENTRY alGetBooleanv(ALenum param, ALboolean *values) AL_API_NOEXCEPT { LOCK; bool ok; ALdouble v = StateValue(param, ok); if (!ok || !values) { SetError(AL_INVALID_ENUM); return; } *values = v != 0.0 ? AL_TRUE : AL_FALSE; }
	AL_API void AL_APIENTRY alGetIntegerv(ALenum param, ALint *values) AL_API_NOEXCEPT { LOCK; bool ok; ALdouble v = StateValue(param, ok); if (!ok || !values) { SetError(AL_INVALID_ENUM); return; } *values = (ALint)v; }
	AL_API void AL_APIENTRY alGetFloatv(ALenum param, ALfloat *values) AL_API_NOEXCEPT { LOCK; bool ok; ALdouble v = StateValue(param, ok); if (!ok || !values) { SetError(AL_INVALID_ENUM); return; } *values = (ALfloat)v; }
	AL_API void AL_APIENTRY alGetDoublev(ALenum param, ALdouble *values) AL_API_NOEXCEPT { LOCK; bool ok; ALdouble v = StateValue(param, ok); if (!ok || !values) { SetError(AL_INVALID_ENUM); return; } *values = v; }
	AL_API ALboolean AL_APIENTRY alGetBoolean(ALenum param) AL_API_NOEXCEPT { ALboolean v = AL_FALSE; alGetBooleanv(param, &v); return v; }
	AL_API ALint AL_APIENTRY alGetInteger(ALenum param) AL_API_NOEXCEPT { ALint v = 0; alGetIntegerv(param, &v); return v; }
	AL_API ALfloat AL_APIENTRY alGetFloat(ALenum param) AL_API_NOEXCEPT { ALfloat v = 0.0f; alGetFloatv(param, &v); return v; }
	AL_API ALdouble AL_APIENTRY alGetDouble(ALenum param) AL_API_NOEXCEPT { ALdouble v = 0.0; alGetDoublev(param, &v); return v; }

	AL_API ALenum AL_APIENTRY alGetError(void) AL_API_NOEXCEPT
	{
		LOCK;
		ALenum error = S().error;
		S().error = AL_NO_ERROR;
		return error;
	}

	AL_API ALboolean AL_APIENTRY alIsExtensionPresent(const ALchar *name) AL_API_NOEXCEPT
	{
		return name && strcasecmp(name, "AL_EXT_FLOAT32") == 0 ? AL_TRUE : AL_FALSE;
	}

	AL_API void *AL_APIENTRY alGetProcAddress(const ALchar *) AL_API_NOEXCEPT { return nullptr; }

	AL_API ALenum AL_APIENTRY alGetEnumValue(const ALchar *name) AL_API_NOEXCEPT
	{
		if (!name) return 0;
		if (!strcmp(name, "AL_FORMAT_MONO_FLOAT32")) return AL_FORMAT_MONO_FLOAT32;
		if (!strcmp(name, "AL_FORMAT_STEREO_FLOAT32")) return AL_FORMAT_STEREO_FLOAT32;
		if (!strcmp(name, "AL_FORMAT_MONO16")) return AL_FORMAT_MONO16;
		if (!strcmp(name, "AL_FORMAT_STEREO16")) return AL_FORMAT_STEREO16;
		if (!strcmp(name, "AL_FORMAT_MONO8")) return AL_FORMAT_MONO8;
		if (!strcmp(name, "AL_FORMAT_STEREO8")) return AL_FORMAT_STEREO8;
		return 0;
	}

	/* ---- listener ---- */

	AL_API void AL_APIENTRY alListenerf(ALenum param, ALfloat value) AL_API_NOEXCEPT
	{
		LOCK;
		if (param == AL_GAIN) { if (value < 0.0f) SetError(AL_INVALID_VALUE); else S().listener.gain = value; }
		else SetError(AL_INVALID_ENUM);
	}

	AL_API void AL_APIENTRY alListener3f(ALenum param, ALfloat a, ALfloat b, ALfloat c) AL_API_NOEXCEPT
	{
		LOCK;
		float *target = param == AL_POSITION ? S().listener.position : param == AL_VELOCITY ? S().listener.velocity : nullptr;
		if (!target) { SetError(AL_INVALID_ENUM); return; }
		target[0] = a; target[1] = b; target[2] = c;
	}

	AL_API void AL_APIENTRY alListenerfv(ALenum param, const ALfloat *values) AL_API_NOEXCEPT
	{
		LOCK;
		if (!values) { SetError(AL_INVALID_VALUE); return; }
		switch (param)
		{
			case AL_GAIN: alListenerf(param, values[0]); break;
			case AL_POSITION: case AL_VELOCITY: alListener3f(param, values[0], values[1], values[2]); break;
			case AL_ORIENTATION: std::memcpy(S().listener.orientation, values, sizeof(S().listener.orientation)); break;
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alListeneri(ALenum param, ALint value) AL_API_NOEXCEPT { alListenerf(param, (ALfloat)value); }
	AL_API void AL_APIENTRY alListener3i(ALenum param, ALint a, ALint b, ALint c) AL_API_NOEXCEPT { alListener3f(param, (ALfloat)a, (ALfloat)b, (ALfloat)c); }
	AL_API void AL_APIENTRY alListeneriv(ALenum param, const ALint *values) AL_API_NOEXCEPT
	{
		if (!values) { LOCK; SetError(AL_INVALID_VALUE); return; }
		ALfloat converted[6];
		int count = param == AL_ORIENTATION ? 6 : (param == AL_GAIN ? 1 : 3);
		for (int i = 0; i < count; i++) converted[i] = (ALfloat)values[i];
		alListenerfv(param, converted);
	}

	AL_API void AL_APIENTRY alGetListenerf(ALenum param, ALfloat *value) AL_API_NOEXCEPT
	{
		LOCK;
		if (!value) { SetError(AL_INVALID_VALUE); return; }
		if (param == AL_GAIN) *value = S().listener.gain; else SetError(AL_INVALID_ENUM);
	}

	AL_API void AL_APIENTRY alGetListener3f(ALenum param, ALfloat *a, ALfloat *b, ALfloat *c) AL_API_NOEXCEPT
	{
		LOCK;
		const float *source = param == AL_POSITION ? S().listener.position : param == AL_VELOCITY ? S().listener.velocity : nullptr;
		if (!source) { SetError(AL_INVALID_ENUM); return; }
		if (!a || !b || !c) { SetError(AL_INVALID_VALUE); return; }
		*a = source[0]; *b = source[1]; *c = source[2];
	}

	AL_API void AL_APIENTRY alGetListenerfv(ALenum param, ALfloat *values) AL_API_NOEXCEPT
	{
		LOCK;
		if (!values) { SetError(AL_INVALID_VALUE); return; }
		switch (param)
		{
			case AL_GAIN: values[0] = S().listener.gain; break;
			case AL_POSITION: std::memcpy(values, S().listener.position, 3 * sizeof(float)); break;
			case AL_VELOCITY: std::memcpy(values, S().listener.velocity, 3 * sizeof(float)); break;
			case AL_ORIENTATION: std::memcpy(values, S().listener.orientation, 6 * sizeof(float)); break;
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alGetListeneri(ALenum param, ALint *value) AL_API_NOEXCEPT { ALfloat v = 0.0f; alGetListenerf(param, &v); if (value) *value = (ALint)v; }
	AL_API void AL_APIENTRY alGetListener3i(ALenum param, ALint *a, ALint *b, ALint *c) AL_API_NOEXCEPT
	{
		ALfloat x = 0, y = 0, z = 0;
		alGetListener3f(param, &x, &y, &z);
		if (a) *a = (ALint)x;
		if (b) *b = (ALint)y;
		if (c) *c = (ALint)z;
	}
	AL_API void AL_APIENTRY alGetListeneriv(ALenum param, ALint *values) AL_API_NOEXCEPT
	{
		ALfloat converted[6] = { 0 };
		alGetListenerfv(param, converted);
		if (!values) return;
		int count = param == AL_ORIENTATION ? 6 : (param == AL_GAIN ? 1 : 3);
		for (int i = 0; i < count; i++) values[i] = (ALint)converted[i];
	}

	/* ---- buffers ---- */

	AL_API void AL_APIENTRY alGenBuffers(ALsizei count, ALuint *ids) AL_API_NOEXCEPT
	{
		LOCK;
		if (count < 0 || (count > 0 && !ids)) { SetError(AL_INVALID_VALUE); return; }
		for (ALsizei i = 0; i < count; i++)
		{
			ALuint id = S().nextId++;
			S().buffers[id] = Buffer();
			ids[i] = id;
		}
	}

	AL_API void AL_APIENTRY alDeleteBuffers(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT
	{
		LOCK;
		if (count < 0 || (count > 0 && !ids)) { SetError(AL_INVALID_VALUE); return; }
		for (ALsizei i = 0; i < count; i++)
		{
			if (ids[i] == 0) continue;
			if (!FindBuffer(ids[i])) { SetError(AL_INVALID_NAME); return; }
			if (BufferInUse(ids[i])) { SetError(AL_INVALID_OPERATION); return; }
		}
		for (ALsizei i = 0; i < count; i++)
			if (ids[i] != 0) S().buffers.erase(ids[i]);
	}

	AL_API ALboolean AL_APIENTRY alIsBuffer(ALuint id) AL_API_NOEXCEPT { LOCK; return id == 0 || FindBuffer(id) ? AL_TRUE : AL_FALSE; }

	AL_API void AL_APIENTRY alBufferData(ALuint id, ALenum format, const ALvoid *data, ALsizei size, ALsizei frequency) AL_API_NOEXCEPT
	{
		LOCK;
		Buffer *buffer = FindBuffer(id);
		if (!buffer) { SetError(AL_INVALID_NAME); return; }
		if (BufferInUse(id)) { SetError(AL_INVALID_OPERATION); return; }
		int channels = 0, bits = 0;
		if (!ConvertFormat(format, channels, bits)) { SetError(AL_INVALID_ENUM); return; }
		if (size < 0 || frequency <= 0 || (size > 0 && !data)) { SetError(AL_INVALID_VALUE); return; }

		const int frameBytes = channels * bits / 8;
		const int frames = size / frameBytes;
		const size_t count = (size_t)frames * channels;
		try
		{
			buffer->samples.assign(count, 0);
		}
		catch (...)
		{
			SetError(AL_OUT_OF_MEMORY);
			ORBIS_ERROR("audio: out of memory for a %d byte buffer", (int)size);
			return;
		}

		if (bits == 16)
		{
			std::memcpy(buffer->samples.data(), data, count * sizeof(int16_t));
		}
		else if (bits == 8)
		{
			const uint8_t *in = (const uint8_t *)data;
			for (size_t i = 0; i < count; i++) buffer->samples[i] = (int16_t)(((int)in[i] - 128) << 8);
		}
		else
		{
			const float *in = (const float *)data;
			for (size_t i = 0; i < count; i++)
			{
				float value = in[i] * 32767.0f;
				buffer->samples[i] = (int16_t)(value > 32767.0f ? 32767.0f : (value < -32768.0f ? -32768.0f : value));
			}
		}

		buffer->channels = channels;
		buffer->bits = bits;
		buffer->frequency = frequency;
		buffer->frames = frames;
		buffer->bytes = frames * frameBytes;
	}

	AL_API void AL_APIENTRY alBufferf(ALuint id, ALenum, ALfloat) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alBuffer3f(ALuint id, ALenum, ALfloat, ALfloat, ALfloat) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alBufferfv(ALuint id, ALenum, const ALfloat *) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alBufferi(ALuint id, ALenum, ALint) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alBuffer3i(ALuint id, ALenum, ALint, ALint, ALint) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alBufferiv(ALuint id, ALenum, const ALint *) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }

	AL_API void AL_APIENTRY alGetBufferi(ALuint id, ALenum param, ALint *value) AL_API_NOEXCEPT
	{
		LOCK;
		Buffer *buffer = FindBuffer(id);
		if (!buffer) { SetError(AL_INVALID_NAME); return; }
		if (!value) { SetError(AL_INVALID_VALUE); return; }
		switch (param)
		{
			case AL_FREQUENCY: *value = buffer->frequency; break;
			case AL_BITS: *value = buffer->bits; break;
			case AL_CHANNELS: *value = buffer->channels; break;
			case AL_SIZE: *value = buffer->bytes; break;
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alGetBufferiv(ALuint id, ALenum param, ALint *values) AL_API_NOEXCEPT { alGetBufferi(id, param, values); }
	AL_API void AL_APIENTRY alGetBuffer3i(ALuint id, ALenum, ALint *, ALint *, ALint *) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alGetBufferf(ALuint id, ALenum param, ALfloat *value) AL_API_NOEXCEPT { ALint v = 0; alGetBufferi(id, param, &v); if (value) *value = (ALfloat)v; }
	AL_API void AL_APIENTRY alGetBuffer3f(ALuint id, ALenum, ALfloat *, ALfloat *, ALfloat *) AL_API_NOEXCEPT { LOCK; SetError(FindBuffer(id) ? AL_INVALID_ENUM : AL_INVALID_NAME); }
	AL_API void AL_APIENTRY alGetBufferfv(ALuint id, ALenum param, ALfloat *values) AL_API_NOEXCEPT { alGetBufferf(id, param, values); }

	/* ---- sources ---- */

	AL_API void AL_APIENTRY alGenSources(ALsizei count, ALuint *ids) AL_API_NOEXCEPT
	{
		LOCK;
		if (count < 0 || (count > 0 && !ids)) { SetError(AL_INVALID_VALUE); return; }
		for (ALsizei i = 0; i < count; i++)
		{
			ALuint id = S().nextId++;
			S().sources[id] = Source();
			ids[i] = id;
		}
	}

	AL_API void AL_APIENTRY alDeleteSources(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT
	{
		LOCK;
		if (count < 0 || (count > 0 && !ids)) { SetError(AL_INVALID_VALUE); return; }
		for (ALsizei i = 0; i < count; i++)
			if (!FindSource(ids[i])) { SetError(AL_INVALID_NAME); return; }
		for (ALsizei i = 0; i < count; i++)
			S().sources.erase(ids[i]);
	}

	AL_API ALboolean AL_APIENTRY alIsSource(ALuint id) AL_API_NOEXCEPT { LOCK; return FindSource(id) ? AL_TRUE : AL_FALSE; }

	static void SetOffset(Source &source, ALenum unit, double value)
	{
		if (value < 0.0) { SetError(AL_INVALID_VALUE); return; }
		if (source.state == AL_PLAYING || source.state == AL_PAUSED)
		{
			Seek(source, unit, value);
		}
		else
		{
			Source probe = source;
			Seek(probe, unit, value);
			source.pendingOffset = QueueFrames(probe, probe.current) + probe.frame;
		}
	}

	AL_API void AL_APIENTRY alSourcef(ALuint id, ALenum param, ALfloat value) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		switch (param)
		{
			case AL_GAIN: if (value < 0.0f) SetError(AL_INVALID_VALUE); else source->gain = value; break;
			case AL_MIN_GAIN: source->minGain = value; break;
			case AL_MAX_GAIN: source->maxGain = value; break;
			case AL_PITCH: if (value < 0.0f) SetError(AL_INVALID_VALUE); else source->pitch = value; break;
			case AL_REFERENCE_DISTANCE: source->referenceDistance = value; break;
			case AL_ROLLOFF_FACTOR: source->rolloff = value; break;
			case AL_MAX_DISTANCE: source->maxDistance = value; break;
			case AL_CONE_INNER_ANGLE: source->coneInner = value; break;
			case AL_CONE_OUTER_ANGLE: source->coneOuter = value; break;
			case AL_CONE_OUTER_GAIN: source->coneOuterGain = value; break;
			case AL_SEC_OFFSET: case AL_SAMPLE_OFFSET: case AL_BYTE_OFFSET: SetOffset(*source, param, value); break;
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alSource3f(ALuint id, ALenum param, ALfloat a, ALfloat b, ALfloat c) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		float *target = param == AL_POSITION ? source->position : param == AL_VELOCITY ? source->velocity
		              : param == AL_DIRECTION ? source->direction : nullptr;
		if (!target) { SetError(AL_INVALID_ENUM); return; }
		target[0] = a; target[1] = b; target[2] = c;
	}

	AL_API void AL_APIENTRY alSourcefv(ALuint id, ALenum param, const ALfloat *values) AL_API_NOEXCEPT
	{
		if (!values) { LOCK; SetError(AL_INVALID_VALUE); return; }
		if (param == AL_POSITION || param == AL_VELOCITY || param == AL_DIRECTION)
			alSource3f(id, param, values[0], values[1], values[2]);
		else
			alSourcef(id, param, values[0]);
	}

	AL_API void AL_APIENTRY alSourcei(ALuint id, ALenum param, ALint value) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		switch (param)
		{
			case AL_LOOPING: source->looping = value != 0; break;
			case AL_SOURCE_RELATIVE: source->relative = value != 0; break;
			case AL_BUFFER:
			{
				if (source->state == AL_PLAYING || source->state == AL_PAUSED) { SetError(AL_INVALID_OPERATION); return; }
				if (value != 0 && !FindBuffer((ALuint)value)) { SetError(AL_INVALID_VALUE); return; }
				source->queue.clear();
				if (value != 0)
				{
					source->queue.push_back((ALuint)value);
					source->type = AL_STATIC;
				}
				else
				{
					source->type = AL_UNDETERMINED;
				}
				Rewind(*source);
				source->pendingOffset = -1.0;
				break;
			}
			case AL_SEC_OFFSET: case AL_SAMPLE_OFFSET: case AL_BYTE_OFFSET: SetOffset(*source, param, value); break;
			case AL_GAIN: case AL_PITCH: case AL_MIN_GAIN: case AL_MAX_GAIN: case AL_REFERENCE_DISTANCE:
			case AL_ROLLOFF_FACTOR: case AL_MAX_DISTANCE: case AL_CONE_INNER_ANGLE: case AL_CONE_OUTER_ANGLE:
				alSourcef(id, param, (ALfloat)value);
				break;
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alSource3i(ALuint id, ALenum param, ALint a, ALint b, ALint c) AL_API_NOEXCEPT { alSource3f(id, param, (ALfloat)a, (ALfloat)b, (ALfloat)c); }
	AL_API void AL_APIENTRY alSourceiv(ALuint id, ALenum param, const ALint *values) AL_API_NOEXCEPT
	{
		if (!values) { LOCK; SetError(AL_INVALID_VALUE); return; }
		if (param == AL_POSITION || param == AL_VELOCITY || param == AL_DIRECTION)
			alSource3i(id, param, values[0], values[1], values[2]);
		else
			alSourcei(id, param, values[0]);
	}

	AL_API void AL_APIENTRY alGetSourcef(ALuint id, ALenum param, ALfloat *value) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (!value) { SetError(AL_INVALID_VALUE); return; }
		switch (param)
		{
			case AL_GAIN: *value = source->gain; break;
			case AL_MIN_GAIN: *value = source->minGain; break;
			case AL_MAX_GAIN: *value = source->maxGain; break;
			case AL_PITCH: *value = source->pitch; break;
			case AL_REFERENCE_DISTANCE: *value = source->referenceDistance; break;
			case AL_ROLLOFF_FACTOR: *value = source->rolloff; break;
			case AL_MAX_DISTANCE: *value = source->maxDistance; break;
			case AL_CONE_INNER_ANGLE: *value = source->coneInner; break;
			case AL_CONE_OUTER_ANGLE: *value = source->coneOuter; break;
			case AL_CONE_OUTER_GAIN: *value = source->coneOuterGain; break;
			case AL_SEC_OFFSET: *value = (ALfloat)OffsetSeconds(*source); break;
			case AL_SAMPLE_OFFSET: *value = (ALfloat)OffsetFrames(*source); break;
			case AL_BYTE_OFFSET:
			{
				double frames = OffsetFrames(*source);
				Buffer *first = source->queue.empty() ? nullptr : FindBuffer(source->queue[0]);
				*value = first ? (ALfloat)(frames * first->channels * first->bits / 8) : 0.0f;
				break;
			}
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alGetSource3f(ALuint id, ALenum param, ALfloat *a, ALfloat *b, ALfloat *c) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		const float *from = param == AL_POSITION ? source->position : param == AL_VELOCITY ? source->velocity
		                  : param == AL_DIRECTION ? source->direction : nullptr;
		if (!from) { SetError(AL_INVALID_ENUM); return; }
		if (!a || !b || !c) { SetError(AL_INVALID_VALUE); return; }
		*a = from[0]; *b = from[1]; *c = from[2];
	}

	AL_API void AL_APIENTRY alGetSourcefv(ALuint id, ALenum param, ALfloat *values) AL_API_NOEXCEPT
	{
		if (!values) { LOCK; SetError(AL_INVALID_VALUE); return; }
		if (param == AL_POSITION || param == AL_VELOCITY || param == AL_DIRECTION)
			alGetSource3f(id, param, &values[0], &values[1], &values[2]);
		else
			alGetSourcef(id, param, values);
	}

	AL_API void AL_APIENTRY alGetSourcei(ALuint id, ALenum param, ALint *value) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (!value) { SetError(AL_INVALID_VALUE); return; }
		switch (param)
		{
			case AL_SOURCE_STATE: *value = source->state; break;
			case AL_SOURCE_TYPE: *value = source->type; break;
			case AL_LOOPING: *value = source->looping ? AL_TRUE : AL_FALSE; break;
			case AL_SOURCE_RELATIVE: *value = source->relative ? AL_TRUE : AL_FALSE; break;
			case AL_BUFFER:
				if (source->queue.empty()) *value = 0;
				else *value = (ALint)source->queue[std::min(source->current, source->queue.size() - 1)];
				break;
			case AL_BUFFERS_QUEUED: *value = (ALint)source->queue.size(); break;
			case AL_BUFFERS_PROCESSED:
				if (source->state == AL_STOPPED) *value = (ALint)source->queue.size();
				else if (source->state == AL_INITIAL || source->looping) *value = 0;
				else *value = (ALint)std::min(source->current, source->queue.size());
				break;
			case AL_SEC_OFFSET: case AL_SAMPLE_OFFSET: case AL_BYTE_OFFSET:
			case AL_GAIN: case AL_PITCH: case AL_MIN_GAIN: case AL_MAX_GAIN: case AL_REFERENCE_DISTANCE:
			case AL_ROLLOFF_FACTOR: case AL_MAX_DISTANCE: case AL_CONE_INNER_ANGLE: case AL_CONE_OUTER_ANGLE:
			{
				ALfloat v = 0.0f;
				alGetSourcef(id, param, &v);
				*value = (ALint)v;
				break;
			}
			default: SetError(AL_INVALID_ENUM);
		}
	}

	AL_API void AL_APIENTRY alGetSource3i(ALuint id, ALenum param, ALint *a, ALint *b, ALint *c) AL_API_NOEXCEPT
	{
		ALfloat x = 0, y = 0, z = 0;
		alGetSource3f(id, param, &x, &y, &z);
		if (a) *a = (ALint)x;
		if (b) *b = (ALint)y;
		if (c) *c = (ALint)z;
	}

	AL_API void AL_APIENTRY alGetSourceiv(ALuint id, ALenum param, ALint *values) AL_API_NOEXCEPT
	{
		if (!values) { LOCK; SetError(AL_INVALID_VALUE); return; }
		if (param == AL_POSITION || param == AL_VELOCITY || param == AL_DIRECTION)
			alGetSource3i(id, param, &values[0], &values[1], &values[2]);
		else
			alGetSourcei(id, param, values);
	}

	AL_API void AL_APIENTRY alSourcePlay(ALuint id) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (source->state == AL_PAUSED)
		{
			source->state = AL_PLAYING;
			return;
		}
		Rewind(*source);
		if (source->pendingOffset >= 0.0)
		{
			source->state = AL_PLAYING;
			Seek(*source, AL_SAMPLE_OFFSET, source->pendingOffset);
			source->pendingOffset = -1.0;
		}
		source->state = source->queue.empty() ? AL_STOPPED : AL_PLAYING;
	}

	AL_API void AL_APIENTRY alSourceStop(ALuint id) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (source->state != AL_INITIAL)
		{
			source->state = AL_STOPPED;
			source->current = source->queue.size();
			source->frame = 0.0;
		}
		source->pendingOffset = -1.0;
	}

	AL_API void AL_APIENTRY alSourceRewind(ALuint id) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		source->state = AL_INITIAL;
		source->pendingOffset = -1.0;
		Rewind(*source);
	}

	AL_API void AL_APIENTRY alSourcePause(ALuint id) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (source->state == AL_PLAYING)
			source->state = AL_PAUSED;
	}

	AL_API void AL_APIENTRY alSourcePlayv(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT { LOCK; for (ALsizei i = 0; ids && i < count; i++) alSourcePlay(ids[i]); }
	AL_API void AL_APIENTRY alSourceStopv(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT { LOCK; for (ALsizei i = 0; ids && i < count; i++) alSourceStop(ids[i]); }
	AL_API void AL_APIENTRY alSourceRewindv(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT { LOCK; for (ALsizei i = 0; ids && i < count; i++) alSourceRewind(ids[i]); }
	AL_API void AL_APIENTRY alSourcePausev(ALsizei count, const ALuint *ids) AL_API_NOEXCEPT { LOCK; for (ALsizei i = 0; ids && i < count; i++) alSourcePause(ids[i]); }

	AL_API void AL_APIENTRY alSourceQueueBuffers(ALuint id, ALsizei count, const ALuint *buffers) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (count < 0 || (count > 0 && !buffers)) { SetError(AL_INVALID_VALUE); return; }
		if (source->type == AL_STATIC) { SetError(AL_INVALID_OPERATION); return; }
		for (ALsizei i = 0; i < count; i++)
			if (buffers[i] != 0 && !FindBuffer(buffers[i])) { SetError(AL_INVALID_NAME); return; }
		bool wasDrained = source->state == AL_PLAYING && source->current >= source->queue.size();
		for (ALsizei i = 0; i < count; i++)
			if (buffers[i] != 0) source->queue.push_back(buffers[i]);
		if (wasDrained) source->frame = 0.0;
		source->type = AL_STREAMING;
	}

	AL_API void AL_APIENTRY alSourceUnqueueBuffers(ALuint id, ALsizei count, ALuint *buffers) AL_API_NOEXCEPT
	{
		LOCK;
		Source *source = FindSource(id);
		if (!source) { SetError(AL_INVALID_NAME); return; }
		if (count < 0 || (count > 0 && !buffers)) { SetError(AL_INVALID_VALUE); return; }
		size_t processed = source->state == AL_STOPPED ? source->queue.size()
		                 : source->state == AL_INITIAL ? 0 : std::min(source->current, source->queue.size());
		if ((size_t)count > processed || source->looping) { SetError(AL_INVALID_VALUE); return; }
		for (ALsizei i = 0; i < count; i++) buffers[i] = source->queue[i];
		source->queue.erase(source->queue.begin(), source->queue.begin() + count);
		source->current = source->current >= (size_t)count ? source->current - count : 0;
		if (source->queue.empty() && source->type == AL_STREAMING) source->type = AL_UNDETERMINED;
	}

	/* ---- helpers for OrbisAudioExt.c ---- */

	void OrbisAudioSetError(int error)
	{
		LOCK;
		SetError((ALenum)error);
	}

	void OrbisAudioSetPaused(int paused)
	{
		LOCK;
		S().suspended = paused != 0;
		ORBIS_INFO("audio: output %s", paused ? "paused" : "resumed");
	}

	/* ---- ALC ---- */

	ALC_API ALCdevice *ALC_APIENTRY alcOpenDevice(const ALCchar *) ALC_API_NOEXCEPT
	{
		LOCK;
		if (g_deviceOpen) return (ALCdevice *)&g_device;
		if (!StartOutput()) { S().alcError = ALC_INVALID_DEVICE; return nullptr; }
		g_deviceOpen = true;
		return (ALCdevice *)&g_device;
	}

	ALC_API ALCboolean ALC_APIENTRY alcCloseDevice(ALCdevice *device) ALC_API_NOEXCEPT
	{
		if ((Device *)device != &g_device || !g_deviceOpen) { S().alcError = ALC_INVALID_DEVICE; return ALC_FALSE; }
		StopOutput();
		g_deviceOpen = false;
		return ALC_TRUE;
	}

	ALC_API ALCcontext *ALC_APIENTRY alcCreateContext(ALCdevice *device, const ALCint *) ALC_API_NOEXCEPT
	{
		LOCK;
		if ((Device *)device != &g_device || !g_deviceOpen) { S().alcError = ALC_INVALID_DEVICE; return nullptr; }
		g_context.device = &g_device;
		g_contextCreated = true;
		return (ALCcontext *)&g_context;
	}

	ALC_API ALCboolean ALC_APIENTRY alcMakeContextCurrent(ALCcontext *context) ALC_API_NOEXCEPT
	{
		LOCK;
		if (context && (Context *)context != &g_context) { S().alcError = ALC_INVALID_CONTEXT; return ALC_FALSE; }
		g_current = (Context *)context;
		return ALC_TRUE;
	}

	ALC_API void ALC_APIENTRY alcProcessContext(ALCcontext *) ALC_API_NOEXCEPT { LOCK; S().suspended = false; }
	ALC_API void ALC_APIENTRY alcSuspendContext(ALCcontext *) ALC_API_NOEXCEPT { LOCK; S().suspended = true; }

	ALC_API void ALC_APIENTRY alcDestroyContext(ALCcontext *context) ALC_API_NOEXCEPT
	{
		LOCK;
		if ((Context *)context != &g_context) { S().alcError = ALC_INVALID_CONTEXT; return; }
		if (g_current == &g_context) g_current = nullptr;
		g_contextCreated = false;
	}

	ALC_API ALCcontext *ALC_APIENTRY alcGetCurrentContext(void) ALC_API_NOEXCEPT { return (ALCcontext *)g_current; }
	ALC_API ALCdevice *ALC_APIENTRY alcGetContextsDevice(ALCcontext *context) ALC_API_NOEXCEPT
	{
		return (Context *)context == &g_context ? (ALCdevice *)&g_device : nullptr;
	}

	ALC_API ALCenum ALC_APIENTRY alcGetError(ALCdevice *) ALC_API_NOEXCEPT
	{
		LOCK;
		ALCenum error = S().alcError;
		S().alcError = ALC_NO_ERROR;
		return error;
	}

	ALC_API ALCboolean ALC_APIENTRY alcIsExtensionPresent(ALCdevice *, const ALCchar *name) ALC_API_NOEXCEPT
	{
		return name && strcasecmp(name, "ALC_ENUMERATION_EXT") == 0 ? ALC_TRUE : ALC_FALSE;
	}

	ALC_API ALCvoid *ALC_APIENTRY alcGetProcAddress(ALCdevice *, const ALCchar *) ALC_API_NOEXCEPT { return nullptr; }
	ALC_API ALCenum ALC_APIENTRY alcGetEnumValue(ALCdevice *, const ALCchar *) ALC_API_NOEXCEPT { return 0; }

	ALC_API const ALCchar *ALC_APIENTRY alcGetString(ALCdevice *, ALCenum param) ALC_API_NOEXCEPT
	{
		switch (param)
		{
			case ALC_DEFAULT_DEVICE_SPECIFIER:
			case ALC_DEVICE_SPECIFIER:
			case ALC_DEFAULT_ALL_DEVICES_SPECIFIER:
				return "PS4 Audio Out";
			case ALC_ALL_DEVICES_SPECIFIER:
				return "PS4 Audio Out\0";
			case ALC_CAPTURE_DEVICE_SPECIFIER:
			case ALC_CAPTURE_DEFAULT_DEVICE_SPECIFIER:
				return "\0";
			case ALC_EXTENSIONS: return "ALC_ENUMERATION_EXT";
			case ALC_NO_ERROR: return "No Error";
			case ALC_INVALID_DEVICE: return "Invalid Device";
			case ALC_INVALID_CONTEXT: return "Invalid Context";
			case ALC_INVALID_ENUM: return "Invalid Enum";
			case ALC_INVALID_VALUE: return "Invalid Value";
			case ALC_OUT_OF_MEMORY: return "Out of Memory";
			default: S().alcError = ALC_INVALID_ENUM; return nullptr;
		}
	}

	ALC_API void ALC_APIENTRY alcGetIntegerv(ALCdevice *, ALCenum param, ALCsizei size, ALCint *values) ALC_API_NOEXCEPT
	{
		if (!values || size <= 0) { S().alcError = ALC_INVALID_VALUE; return; }
		switch (param)
		{
			case ALC_MAJOR_VERSION: values[0] = 1; break;
			case ALC_MINOR_VERSION: values[0] = 1; break;
			case ALC_FREQUENCY: values[0] = kRate; break;
			case ALC_REFRESH: values[0] = kRate / kFrames; break;
			case ALC_SYNC: values[0] = ALC_FALSE; break;
			case ALC_MONO_SOURCES: values[0] = 255; break;
			case ALC_STEREO_SOURCES: values[0] = 255; break;
			case ALC_ATTRIBUTES_SIZE: values[0] = 11; break;
			case ALC_ALL_ATTRIBUTES:
			{
				const ALCint attributes[] = { ALC_FREQUENCY, kRate, ALC_REFRESH, kRate / kFrames, ALC_SYNC, ALC_FALSE,
				                              ALC_MONO_SOURCES, 255, ALC_STEREO_SOURCES, 255, 0 };
				for (ALCsizei i = 0; i < size && i < 11; i++) values[i] = attributes[i];
				break;
			}
			case ALC_CAPTURE_SAMPLES: values[0] = 0; break;
			default: S().alcError = ALC_INVALID_ENUM;
		}
	}

	ALC_API ALCdevice *ALC_APIENTRY alcCaptureOpenDevice(const ALCchar *, ALCuint, ALCenum, ALCsizei) ALC_API_NOEXCEPT
	{
		S().alcError = ALC_INVALID_VALUE;
		return nullptr;
	}
	ALC_API ALCboolean ALC_APIENTRY alcCaptureCloseDevice(ALCdevice *) ALC_API_NOEXCEPT { S().alcError = ALC_INVALID_DEVICE; return ALC_FALSE; }
	ALC_API void ALC_APIENTRY alcCaptureStart(ALCdevice *) ALC_API_NOEXCEPT { S().alcError = ALC_INVALID_DEVICE; }
	ALC_API void ALC_APIENTRY alcCaptureStop(ALCdevice *) ALC_API_NOEXCEPT { S().alcError = ALC_INVALID_DEVICE; }
	ALC_API void ALC_APIENTRY alcCaptureSamples(ALCdevice *, ALCvoid *, ALCsizei) ALC_API_NOEXCEPT { S().alcError = ALC_INVALID_DEVICE; }
}
