#pragma once

namespace lime
{
	namespace orbis
	{
		void ShaderSource(unsigned int shader, const char *source);
		void CompileShader(unsigned int shader);
		bool ShaderParameter(unsigned int shader, int pname, int *value);
		const char *ShaderInfoLog(unsigned int shader);
		void AttachShader(unsigned int program, unsigned int shader);
		bool ProgramParameter(unsigned int program, int pname, int *value);
		void ForgetProgram(unsigned int program);
		unsigned int UseProgram(unsigned int program);
		bool DrawSkipped();
		void ForgetShader(unsigned int shader);
		void ShadersReport();

	} // namespace orbis
} // namespace lime
