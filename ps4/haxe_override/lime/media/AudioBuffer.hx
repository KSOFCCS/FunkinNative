package lime.media;

import haxe.Int64;
import haxe.io.Bytes;
import haxe.io.Path;

import lime._internal.backend.native.NativeCFFI;
import lime._internal.format.Base64;
import lime.app.Future;
import lime.app.Promise;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.net.HTTPRequest;
import lime.utils.Log;
import lime.utils.UInt8Array;
#if lime_howlerjs
import lime.media.howlerjs.Howl;
#end

#if (js && html5)
import js.html.Audio;
#end

@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.utils.Assets)
class AudioBuffer
{
	public var bitsPerSample(get, never):Int;

	public var channels:Int;

	public var data:UInt8Array;

	public var dataFormat:AudioFormat;

	public var sampleRate:Int;

	public var src(get, set):Dynamic;

	@:noCompletion private var __srcBuffer:#if lime_cffi ALBuffer #else Dynamic #end;
	@:noCompletion private var __srcCustom:Dynamic;
	@:noCompletion private var __srcHowl:#if lime_howlerjs Howl #else Dynamic #end;
	@:noCompletion private var __srcHowlerDefaultSprite:String;

	#if commonjs
	private static function __init__()
	{
		var p = untyped AudioBuffer.prototype;
		untyped Object.defineProperties(p, {
			"src": {get: p.get_src, set: p.set_src}
		});
	}
	#end

	public function new() {}

	public function dispose():Void
	{
		#if (js && html5 && lime_howlerjs)
		__srcHowl.unload();
		#end
	}

	public static function fromBase64(base64String:String):AudioBuffer
	{
		if (base64String == null)
			return null;

		#if (js && html5 && lime_howlerjs)
		// if base64String doesn't contain codec data, add it.
		if (base64String.indexOf(",") == -1)
		{
			base64String = "data:" + __getCodec(Base64.decode(base64String)) + ";base64," + base64String;
		}

		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: [base64String], preload: true});
		return audioBuffer;
		#elseif (lime_cffi && !macro)
		// if base64String contains codec data, strip it then decode it.
		var base64StringSplit = base64String.split(",");
		var base64StringNoEncoding = base64StringSplit[base64StringSplit.length - 1];
		var decoder:AudioDecoder = AudioDecoder.fromBytes(Base64.decode(base64StringNoEncoding));

		if (decoder != null)
		{
			var buffer:AudioBuffer = new AudioBuffer();
			buffer.sampleRate = decoder.sampleRate;
			buffer.channels = decoder.channels;
			buffer.dataFormat = S16;
			buffer.data = UInt8Array.fromBytes(decoder.decode(Int64.toInt(decoder.total()), buffer.dataFormat));
			return buffer;
		}
		#end

		return null;
	}

	public static function fromBytes(bytes:Bytes):AudioBuffer
	{
		if (bytes == null)
			return null;

		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: ["data:" + __getCodec(bytes) + ";base64," + Base64.encode(bytes)], preload: true});
		return audioBuffer;
		#elseif (lime_cffi && !macro)
		var decoder:AudioDecoder = AudioDecoder.fromBytes(bytes);

		if (decoder != null)
		{
			var buffer:AudioBuffer = new AudioBuffer();
			buffer.sampleRate = decoder.sampleRate;
			buffer.channels = decoder.channels;
			buffer.dataFormat = S16;
			buffer.data = UInt8Array.fromBytes(decoder.decode(Int64.toInt(decoder.total()), buffer.dataFormat));
			return buffer;
		}
		#end

		return null;
	}

	public static function fromFile(path:String):AudioBuffer
	{
		if (path == null)
			return null;

		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: [path], preload: false});
		return audioBuffer;
		#elseif (lime_cffi && !macro)
		var decoder:AudioDecoder = AudioDecoder.fromFile(path);

		if (decoder != null)
		{
			var buffer:AudioBuffer = new AudioBuffer();
			buffer.sampleRate = decoder.sampleRate;
			buffer.channels = decoder.channels;
			buffer.dataFormat = S16;
			buffer.data = UInt8Array.fromBytes(__decodeFile(decoder, path));
			return buffer;
		}
		#end

		return null;
	}

	public static function fromFiles(paths:Array<String>):AudioBuffer
	{
		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: paths, preload: false});
		return audioBuffer;
		#else
		var buffer = null;

		for (path in paths)
		{
			buffer = AudioBuffer.fromFile(path);
			if (buffer != null)
				break;
		}

		return buffer;
		#end
	}

	public static function loadFromFile(path:String):Future<AudioBuffer>
	{
		#if (js && html5)
		var promise = new Promise<AudioBuffer>();

		var audioBuffer = AudioBuffer.fromFile(path);

		if (audioBuffer != null)
		{
			#if (js && html5 && lime_howlerjs)
			if (audioBuffer != null)
			{
				audioBuffer.__srcHowl.on("load", function()
				{
					promise.complete(audioBuffer);
				});

				audioBuffer.__srcHowl.on("loaderror", function(id, msg)
				{
					promise.error(msg);
				});

				audioBuffer.__srcHowl.load();
			}
			#else
			promise.complete(audioBuffer);
			#end
		}
		else
		{
			promise.error(null);
		}

		return promise.future;
		#else
		// TODO: Streaming

		var request = new HTTPRequest<AudioBuffer>();
		return request.load(path).then(function(buffer)
		{
			if (buffer != null)
			{
				return Future.withValue(buffer);
			}
			else
			{
				return cast Future.withError("");
			}
		});
		#end
	}

	public static function loadFromFiles(paths:Array<String>):Future<AudioBuffer>
	{
		#if (js && html5 && lime_howlerjs)
		var promise = new Promise<AudioBuffer>();

		var audioBuffer = AudioBuffer.fromFiles(paths);

		if (audioBuffer != null)
		{
			audioBuffer.__srcHowl.on("load", function()
			{
				promise.complete(audioBuffer);
			});

			audioBuffer.__srcHowl.on("loaderror", function()
			{
				promise.error(null);
			});

			audioBuffer.__srcHowl.load();
		}
		else
		{
			promise.error(null);
		}

		return promise.future;
		#else
		return new Future(fromFiles.bind(paths), true);
		#end
	}

	#if (lime_cffi && !macro)
	private static inline var PARALLEL_MIN_FRAMES:Int = 352800; // ~8 s at 44.1 kHz
	private static inline var PARALLEL_SEGMENTS:Int = 4;

	private static function __decodeFile(decoder:AudioDecoder, path:String):Bytes
	{
		var total = Int64.toInt(decoder.total());

		if (total >= PARALLEL_MIN_FRAMES && decoder.channels > 0 && decoder.canSeek())
		{
			var start = haxe.Timer.stamp();
			var bytes = __decodeParallel(decoder, path, total);

			if (bytes != null)
			{
				trace('audio: decoded ' + Std.int(total / Math.max(1, decoder.sampleRate)) + ' s in '
					+ Std.int((haxe.Timer.stamp() - start) * 1000) + ' ms on ' + PARALLEL_SEGMENTS + ' threads (' + path + ')');
				return bytes;
			}

			trace('audio: parallel decode unavailable, decoding on one thread (' + path + ')');

			if (!decoder.rewind())
			{
				decoder = AudioDecoder.fromFile(path);
				if (decoder == null)
					return null;
			}
		}

		return decoder.decode(total, S16);
	}

	private static function __decodeParallel(decoder:AudioDecoder, path:String, total:Int):Bytes
	{
		var channels = decoder.channels;
		var frameBytes = channels * 2;
		var perSegment = Math.ceil(total / PARALLEL_SEGMENTS);
		var output = Bytes.alloc(total * frameBytes);
		var results = [for (i in 0...PARALLEL_SEGMENTS) false];
		var done = new sys.thread.Lock();
		var started = 0;

		// The main thread only waits: a blocked Lock.wait does not hold up garbage collection.
		for (i in 0...PARALLEL_SEGMENTS)
		{
			var segment = i;
			var first = segment * perSegment;
			var count = Std.int(Math.min(perSegment, total - first));

			if (count <= 0)
			{
				results[segment] = true;
				continue;
			}

			try
			{
				sys.thread.Thread.create(function()
				{
					var ok = false;
					try
					{
						var worker = (segment == 0) ? decoder : AudioDecoder.fromFile(path);
						ok = worker != null && worker.channels == channels
							&& __decodeSegment(worker, output, first, count, frameBytes);
					}
					catch (e:Dynamic) {}
					results[segment] = ok;
					done.release();
				});
				started++;
			}
			catch (e:Dynamic)
			{
				results[segment] = false;
			}
		}

		for (i in 0...started)
			done.wait();

		for (ok in results)
			if (!ok)
				return null;

		return output;
	}

	private static function __decodeSegment(decoder:AudioDecoder, output:Bytes, first:Int, count:Int, frameBytes:Int):Bool
	{
		if (first > 0)
		{
			// Only accept sample-exact seeks, otherwise segment joins would click.
			if (!decoder.seek(Int64.ofInt(first)) || Int64.toInt(decoder.tell()) != first)
				return false;
		}

		var data:Bytes = decoder.decode(count, S16);
		if (data == null || data.length != count * frameBytes)
			return false;

		output.blit(first * frameBytes, data, 0, data.length);
		return true;
	}
	#end

	private static function __getCodec(bytes:Bytes):String
	{
		var signature:String = null;
		try
		{
			signature = bytes.getString(0, 4);
		}
		catch (e:Dynamic)
		{
			
		}

		switch (signature)
		{
			case "OggS":
				return "audio/ogg";
			case "fLaC":
				return "audio/flac";
			case "RIFF" if (bytes.getString(8, 4) == "WAVE"):
				return "audio/wav";
			default:
				switch ([bytes.get(0), bytes.get(1), bytes.get(2)])
				{
					case [73, 68, 51] | [255, 251, _] | [255, 250, _] | [255, 243, _]: return "audio/mp3";
					default:
				}
		}

		Log.error("Unsupported sound format");
		return null;
	}

	// Get & Set Methods
	@:noCompletion private function get_bitsPerSample():Int
	{
		return switch (dataFormat)
		{
			case S16: 16;
			case F32: 32;
			default: 0;
		}
	}

	@:noCompletion private function get_src():Dynamic
	{
		#if (js && html5)
		#if lime_howlerjs
		return __srcHowl;
		#end
		#else
		return __srcCustom;
		#end
	}

	@:noCompletion private function set_src(value:Dynamic):Dynamic
	{
		#if (js && html5)
		#if lime_howlerjs
		return __srcHowl = value;
		#end
		#else
		return __srcCustom = value;
		#end
	}
}
