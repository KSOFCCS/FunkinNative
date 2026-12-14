#pragma once

namespace lime
{
	namespace orbis
	{
		bool GpuInit(int width, int height, bool stencil, bool depth);
		void GpuShutdown();
		bool GpuSwap();
		bool GpuSetSwapInterval(int interval);
		void *GpuGetProcAddress(const char *name);
		void GpuReportProcAddresses();
		void *GpuContext();
		int GpuWidth();
		int GpuHeight();
		unsigned int GpuDefaultFramebuffer();
		void GpuTextureBegin();
		void GpuTextureRetry(unsigned int target, int level, int internalformat, int width, int height, int border, unsigned int format,
			unsigned int type, const void *data);
		void GpuTextureImage(unsigned int target, int level, int width, int height, unsigned int format, unsigned int type);
		bool GpuTextureSubImage(unsigned int target, int level, int xoffset, int yoffset, int width, int height, unsigned int format,
			unsigned int type, const void *data);
		void GpuTextureDeleted(unsigned int texture);
		void GpuTexturesReport();

	} // namespace orbis
} // namespace lime
