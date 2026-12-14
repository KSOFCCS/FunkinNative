#pragma once

#include <hx/CFFI.h>

#include <stdint.h>
#include <string>

namespace lime
{
	namespace orbis
	{
		inline value WideToValue(const wchar_t *text, int length = -1)
		{
			if (!text)
			{
				return alloc_null();
			}

			std::string out;

			for (int i = 0; length < 0 ? text[i] != 0 : i < length; ++i)
			{
				uint32_t c = (uint32_t)text[i];

				if (sizeof(wchar_t) == 2)
				{
					c &= 0xFFFF;
					const bool hasNext = length < 0 ? text[i + 1] != 0 : i + 1 < length;

					if (c >= 0xD800 && c <= 0xDBFF && hasNext)
					{
						const uint32_t low = (uint32_t)text[i + 1] & 0xFFFF;

						if (low >= 0xDC00 && low <= 0xDFFF)
						{
							c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
							++i;
						}
					}
				}

				if (c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF))
				{
					c = 0xFFFD;
				}

				if (c < 0x80)
				{
					out += (char)c;
				}
				else if (c < 0x800)
				{
					out += (char)(0xC0 | (c >> 6));
					out += (char)(0x80 | (c & 0x3F));
				}
				else if (c < 0x10000)
				{
					out += (char)(0xE0 | (c >> 12));
					out += (char)(0x80 | ((c >> 6) & 0x3F));
					out += (char)(0x80 | (c & 0x3F));
				}
				else
				{
					out += (char)(0xF0 | (c >> 18));
					out += (char)(0x80 | ((c >> 12) & 0x3F));
					out += (char)(0x80 | ((c >> 6) & 0x3F));
					out += (char)(0x80 | (c & 0x3F));
				}
			}

			return alloc_string_len(out.c_str(), (int)out.size());
		}

	} // namespace orbis
} // namespace lime
