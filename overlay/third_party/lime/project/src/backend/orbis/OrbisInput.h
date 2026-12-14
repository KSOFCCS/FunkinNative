#pragma once

#include <events/GamepadEvent.h>

namespace lime
{
	namespace orbis
	{
		bool InputInit();
		void InputPoll(GamepadEvent *event);
		
		bool InputConnected(int id);
		void InputSuspendDevices();

		void InputResumeDevices();

	} // namespace orbis
} // namespace lime
