package;

import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.events.Event;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;

// Performance panel, top-left. KSOFCC from Roberix Studios
class NativeOverlay extends Sprite
{
	static inline var TITLE:String = "Funkin' Native";
	static inline var PADDING:Int = 6;
	static inline var MARGIN:Int = 8;
	static inline var REFRESH_SECONDS:Float = 0.5;

	static var instance:NativeOverlay;

	var title:TextField;
	var stats:TextField;

	var frames:Int = 0;
	var sampleStart:Float = 0;
	var fps:Int = 0;
	var peakMb:Float = 0;
	var mode:Int = NativeSettings.STATS_FULL;
	var startFrames:Int = 0;
	var volumeApplied:Bool = false;

	// Installs the performance panel
	public static function install(stage:Stage):Void
	{
		if (instance != null || stage == null)
			return;

		NativeSettings.load();

		instance = new NativeOverlay();
		instance.visible = false;
		stage.addChild(instance);
		setMode(NativeSettings.statsMode);

	}

	public static function setMode(mode:Int):Void
	{
		if (instance == null)
			return;
		var shown = mode != NativeSettings.STATS_OFF;
		var wasShown = instance.visible;
		instance.mode = mode;
		instance.visible = shown;
		instance.title.visible = mode == NativeSettings.STATS_FULL;
		instance.stats.y = instance.title.visible ? instance.title.y + 16 : PADDING - 2;
		if (shown && !wasShown)
		{
			instance.frames = 0;
			instance.sampleStart = haxe.Timer.stamp();
		}
		if (shown)
			instance.refresh();
	}

	function new()
	{
		super();
		mouseEnabled = false;
		mouseChildren = false;

		title = makeField(new TextFormat("_sans", 12, 0xFFFFFF, true));
		title.text = TITLE;
		title.x = PADDING;
		title.y = PADDING - 2;
		addChild(title);

		stats = makeField(new TextFormat("_sans", 11, 0xFFFFFF, false));
		stats.x = PADDING;
		stats.y = title.y + 16;
		addChild(stats);

		x = MARGIN;
		y = MARGIN;

		sampleStart = haxe.Timer.stamp();
		refresh();
		addEventListener(Event.ENTER_FRAME, onFrame);
	}

	static function makeField(format:TextFormat):TextField
	{
		var field = new TextField();
		field.selectable = false;
		field.mouseEnabled = false;
		field.autoSize = TextFieldAutoSize.LEFT;
		field.defaultTextFormat = format;
		return field;
	}

	function onFrame(_:Event):Void
	{
		frames++;

		// apply the saved volume once the game is up
		if (!volumeApplied && flixel.FlxG.state != null && ++startFrames >= 30)
		{
			volumeApplied = true;
			NativeSettings.applyVolume();
		}

		// stay on top (menu sits above)
		if (parent != null && parent.getChildIndex(this) < parent.numChildren - 2)
			parent.setChildIndex(this, parent.numChildren - 2);

		if (!visible)
			return;

		var now = haxe.Timer.stamp();
		var elapsed = now - sampleStart;
		if (elapsed >= REFRESH_SECONDS)
		{
			fps = Math.round(frames / elapsed);
			frames = 0;
			sampleStart = now;
			refresh();
		}
	}

	function refresh():Void
	{
		var usedMb = toMb(cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE));
		var reservedMb = toMb(cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_RESERVED));
		if (usedMb > peakMb)
			peakMb = usedMb;

		var state = flixel.FlxG.state != null ? Type.getClassName(Type.getClass(flixel.FlxG.state)) : "none";
		var dot = state.lastIndexOf(".");
		if (dot >= 0)
			state = state.substr(dot + 1);

		stats.text = mode == NativeSettings.STATS_FPS ? 'FPS: $fps' : 'FPS: $fps\n' + 'GC MEM: ${fmt(usedMb)}mb / ${fmt(reservedMb)}mb\n' + 'GC PEAK: ${fmt(peakMb)}mb\n' + 'STATE: $state';

		var width = Math.max(title.visible ? title.width : 0, stats.width) + PADDING * 2;
		var height = stats.y + stats.height + PADDING - 2;
		graphics.clear();
		graphics.beginFill(0x000000, 0.55);
		graphics.drawRect(0, 0, width, height);
		graphics.endFill();
	}

	static inline function toMb(bytes:Float):Float
		return bytes / (1024 * 1024);

	static inline function fmt(value:Float):String
		return Std.string(Math.round(value * 100) / 100);
}
