package;

import sys.FileSystem;

@:access(lime.app.Application)
@:access(lime.system.System)
@:access(openfl.display.Stage)
@:access(openfl.events.UncaughtErrorEvents)
@:buildXml('<target id="haxe"><lib name="S:/KSOFCC/FridayNative/third_party/lime/ndll/Orbis/liblime.a" /></target>')
@:cppFileCode('#include <unistd.h>\n#include <errno.h>\nextern "C" int lime_register_prims();\n#include <lime/_internal/backend/native/NativeCFFI.h>')
class ApplicationMain
{
  public static inline var DATA_ROOT:String = "/data/FridayNative/";

  static function step(message:String, level:String = "INFO"):Void
  {
    CrashLog.step(message);
    GameLog.write(level, StringTools.replace(message, "funkin: ", ""));
  }

  public static function main():Void
  {
    GameLog.init();
    GameLog.hookTrace();
    step("funkin: main");
    lime.system.System.__registerEntryPoint("Funkin", create);
    create(null);
  }

  public static function create(config:Dynamic):Void
  {
    try
    {
      createUnsafe(config);
    }
    catch (e:Dynamic)
    {
      report("startup", e);
      throw e;
    }
  }

  static function report(where:String, e:Dynamic):Void
  {
    step("funkin: UNCAUGHT ERROR during " + where + ": " + Std.string(e), "ERROR");
    for (line in haxe.CallStack.toString(haxe.CallStack.exceptionStack()).split("\n"))
    {
      if (line.length > 0) step("funkin:   " + line, "ERROR");
    }
  }

  static function createUnsafe(config:Dynamic):Void
  {
    if (!FileSystem.exists(DATA_ROOT + "assets/data"))
    {
      step("funkin: " + DATA_ROOT + "assets is missing or incomplete", "ERROR");
    }

    var chdirResult:Int = untyped __cpp__("::chdir(\"/data/FridayNative\")");
    var chdirErrno:Int = untyped __cpp__("errno");
    step("funkin: chdir(" + DATA_ROOT + ") = " + chdirResult + ", errno " + chdirErrno + "; relative paths: assets "
      + FileSystem.exists("assets") + ", mods " + FileSystem.exists("mods") + ", eboot.bin " + FileSystem.exists("eboot.bin")
      + ", sce_sys " + FileSystem.exists("sce_sys"));

    final appMeta:Map<String, String> = [];
    appMeta.set("build", "102");
    appMeta.set("company", "The Funkin' Crew");
    appMeta.set("file", "Funkin");
    appMeta.set("name", "Friday Night Funkin'");
    appMeta.set("packageName", "me.funkin.fnf");
    appMeta.set("version", "0.8.7");

    step("funkin: creating application");
    var app = new openfl.display.Application(appMeta);

    var attributes:lime.ui.WindowAttributes = {
      allowHighDPI: false,
      alwaysOnTop: false,
      transparent: false,
      borderless: true,
      element: null,
      frameRate: 60,
      fullscreen: true,
      height: 1080,
      hidden: false,
      maximized: false,
      minimized: false,
      parameters: {},
      resizable: false,
      title: "Friday Night Funkin'",
      width: 1920,
      x: 0,
      y: 0,
    };

    attributes.context = {
      antialiasing: 0,
      background: 0x000000,
      colorDepth: 32,
      depth: true,
      hardware: true,
      stencil: true,
      type: null,
      vsync: true
    };

    step("funkin: creating window");
    app.createWindow(attributes);

    var missingAssets = MissingAssetsScreen.missingFiles();
    if (missingAssets.length > 0)
    {
      step("funkin: game data missing (" + missingAssets.join(", ") + "), showing the setup screen", "ERROR");
      MissingAssetsScreen.show((cast app.window : openfl.display.Window).stage);
      var setupResult = app.exec();
      lime.system.System.exit(setupResult);
      return;
    }

    StallProfiler.start(app);

    step("funkin: window created, creating FunkinPreloader");
    var funkinPreloader = new funkin.ui.transition.preload.FunkinPreloader();
    step("funkin: FunkinPreloader created");
    var preloader = new openfl.display.Preloader(funkinPreloader);
    app.preloader.onProgress.add(function(loaded, total)
    {
      @:privateAccess preloader.update(loaded, total);
    });
    app.preloader.onComplete.add(function()
    {
      @:privateAccess preloader.start();
    });

    preloader.onComplete.add(start.bind((cast app.window : openfl.display.Window).stage));
    flixel.FlxG.signals.preStateSwitch.add(GameLog.hookTrace);
    flixel.FlxG.signals.preStateCreate.add(function(_)
    {
      ManifestResources.refreshFontCache();
      cpp.vm.Gc.run(true);
    });
    flixel.FlxG.signals.postStateSwitch.add(function() GameLog.write("INFO", "state: " + Type.getClassName(Type.getClass(flixel.FlxG.state)) + ", " + memoryText()));
    var releaseFrames = 0;
    flixel.FlxG.signals.postUpdate.add(function()
    {
      if (++releaseFrames < 30) return;
      releaseFrames = 0;
      releaseUploadedPixels();
    });
    hookInput(app.window);

    funkin.util.logging.CrashHandler.errorSignal.add(function(message:String)
    {
      step("funkin: uncaught error: " + message, "ERROR");
    });
    funkin.util.logging.CrashHandler.criticalErrorSignal.add(function(message:String)
    {
      step("funkin: critical error: " + message, "ERROR");
    });

    var closeWindow:lime.ui.Window = app.window;
    closeWindow.onClose.add(function()
    {
      GameLog.write("INFO", "window close requested by the game; ignored on PS4 (quit from the PS button)");
      closeWindow.onClose.cancel();
    }, false, 10000);

    step("funkin: registering asset libraries");
    ManifestResources.init(config);

    for (library in ManifestResources.preloadLibraries)
    {
      app.preloader.addLibrary(library);
    }

    for (name in ManifestResources.preloadLibraryNames)
    {
      app.preloader.addLibraryName(name);
    }

    app.preloader.load();

    step("funkin: preloader loading started, exec");
    var result = app.exec();

    lime.system.System.exit(result);
  }

  static function probeAssets(when:String):Void
  {
    for (path in ["assets/data/songs/bopeebo/bopeebo-metadata.json", "assets/data/levels/week1.json"])
    {
      var limeExists = false;
      var openflExists = false;
      var text:String = null;
      var error = "";
      try
      {
        limeExists = lime.utils.Assets.exists(path);
        openflExists = openfl.utils.Assets.exists(path);
        text = lime.utils.Assets.getText(path);
      }
      catch (e:Dynamic)
      {
        error = Std.string(e);
      }
      var onDisk = FileSystem.exists(DATA_ROOT + path);
      var preview = text == null ? "null " + error : text.length + " chars: " + StringTools.replace(StringTools.replace(text.substr(0, 60), "\n", " "), "\r", " ");
      step("funkin: probe [" + when + "] " + path + " lime.exists=" + limeExists + " openfl.exists=" + openflExists + " disk=" + onDisk
        + " text=" + preview);
    }
  }

  static function probeText():Void
  {
    var fonts = openfl.text.Font.enumerateFonts(false);
    var names = ["_sans"];
    for (font in fonts)
    {
      if (names.length < 6 && font.fontName != null) names.push(font.fontName);
    }
    step("funkin: text probe, " + fonts.length + " registered fonts");
    for (name in names)
    {
      var result = "";
      try
      {
        var field = new openfl.text.TextField();
        field.defaultTextFormat = new openfl.text.TextFormat(name, 32, 0xFFFFFF);
        field.width = 400;
        field.height = 48;
        field.text = "Funkin' Native";
        var bitmap = new openfl.display.BitmapData(400, 48, true, 0);
        bitmap.draw(field);
        var covered = 0;
        for (y in 0...48)
          for (x in 0...400)
            if ((bitmap.getPixel32(x, y) >>> 24) != 0) covered++;
        bitmap.dispose();
        result = covered + " pixels, text width " + Std.int(field.textWidth);
      }
      catch (e:Dynamic)
      {
        result = "failed: " + Std.string(e);
      }
      step("funkin: text probe [" + name + "] " + result, result.indexOf("failed") == 0 || StringTools.startsWith(result, "0 ") ? "WARN" : "INFO");
    }
  }

  static function memoryText():String
  {
    var used = cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576;
    var reserved = cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_RESERVED) / 1048576;
    return "memory " + Math.round(used) + " MB used, " + Math.round(reserved) + " MB reserved";
  }

  static function releaseUploadedPixels():Void
  {
    var bitmapFrontEnd:Dynamic = flixel.FlxG.bitmap;
    var cache:Dynamic = bitmapFrontEnd == null ? null : Reflect.field(bitmapFrontEnd, "_cache");
    if (cache == null) return;
    var graphics:Map<String, flixel.graphics.FlxGraphic> = cast cache;

    var released = 0;
    var bytes = 0.0;
    for (graphic in graphics)
    {
      if (graphic == null) continue;
      var bitmap = graphic.bitmap;
      if (bitmap == null || bitmap.image == null || !bitmap.readable) continue;
      if (bitmap.width * bitmap.height < 4096 * 2048) continue;
      if (Reflect.field(bitmap, "__texture") == null) continue;
      bytes += bitmap.width * bitmap.height * 4.0;
      bitmap.disposeImage();
      released++;
    }

    if (released > 0)
    {
      cpp.vm.Gc.run(true);
      GameLog.write("INFO", "memory: released the system memory copy of " + released + " uploaded image(s), " + Math.round(bytes / 1048576)
        + " MB; " + memoryText());
    }
  }

  static var cursorShown:Bool = false;
  static var lastMouseMove:Float = 0;

  static function hookInput(window:lime.ui.Window):Void
  {
    var keyLogs = 0;
    var mouseLogs = 0;
    window.onKeyDown.add(function(code, modifier)
    {
      if (keyLogs++ < 60) GameLog.write("INFO", "input: key down " + Std.string((cast code : Int)) + ", modifier " + Std.string((cast modifier : Int)));
    });
    var clickLogs = 0;
    window.onMouseDown.add(function(x, y, button)
    {
      if (clickLogs++ < 10) GameLog.write("INFO", "input: mouse down " + Std.string((cast button : Int)) + " at " + Math.round(x) + "," + Math.round(y));
      showCursor();
      mouseAsKey((cast button : Int), true);
    });
    window.onMouseUp.add(function(x, y, button)
    {
      mouseAsKey((cast button : Int), false);
    });
    window.onMouseWheel.add(function(deltaX, deltaY, mode)
    {
      showCursor();
      wheelAsKey(deltaY);
    });
    window.onMouseMove.add(function(x, y)
    {
      if (mouseLogs++ < 8) GameLog.write("INFO", "input: mouse move to " + Math.round(x) + "," + Math.round(y));
      showCursor();
    });
    flixel.FlxG.signals.postUpdate.add(function()
    {
      if (pendingKeyUp >= 0 && --pendingKeyUpFrames <= 0)
      {
        sendKey(pendingKeyUp, false);
        pendingKeyUp = -1;
      }

      if (cursorShown && haxe.Timer.stamp() - lastMouseMove > 3.0 && flixel.FlxG.mouse != null)
      {
        flixel.FlxG.mouse.visible = false;
        cursorShown = false;
      }
    });
  }

  static var pendingKeyUp:Int = -1;
  static var pendingKeyUpFrames:Int = 0;

  static function mouseMapsToKeys(wheel:Bool):Bool
  {
    var state = flixel.FlxG.state;
    if (state == null) return false;
    var name = Type.getClassName(Type.getClass(state));
    if (state.subState != null) name += " " + Type.getClassName(Type.getClass(state.subState));
    var lower = name.toLowerCase();
    if (lower.indexOf("editor") >= 0 || lower.indexOf("debug") >= 0) return false;
    if (wheel && lower.indexOf("freeplay") >= 0) return false;
    return true;
  }

  static function mouseAsKey(button:Int, down:Bool):Void
  {
    if (!mouseMapsToKeys(false)) return;
    switch (button)
    {
      case 0: sendKey(openfl.ui.Keyboard.ENTER, down);
      case 2: sendKey(openfl.ui.Keyboard.ESCAPE, down);
      default:
    }
  }

  static function wheelAsKey(deltaY:Float):Void
  {
    if (deltaY == 0 || !mouseMapsToKeys(true)) return;
    if (pendingKeyUp >= 0) sendKey(pendingKeyUp, false);
    var key = deltaY > 0 ? openfl.ui.Keyboard.UP : openfl.ui.Keyboard.DOWN;
    sendKey(key, true);
    pendingKeyUp = key;
    pendingKeyUpFrames = 2;
  }

  static function sendKey(keyCode:Int, down:Bool):Void
  {
    var stage = flixel.FlxG.stage;
    if (stage == null) return;
    var type = down ? openfl.events.KeyboardEvent.KEY_DOWN : openfl.events.KeyboardEvent.KEY_UP;
    stage.dispatchEvent(new openfl.events.KeyboardEvent(type, true, false, 0, keyCode));
  }

  static function showCursor():Void
  {
    lastMouseMove = haxe.Timer.stamp();
    var mouse = flixel.FlxG.mouse;
    if (mouse == null) return;
    if (mouse.useSystemCursor) mouse.useSystemCursor = false;
    if (!mouse.visible)
    {
      mouse.visible = true;
      cursorShown = true;
    }
  }

  public static function start(stage:openfl.display.Stage):Void
  {
    #if (debug || funkin_diagnostics)
    probeAssets("before Polymod");
    #end
    step("funkin: preloader finished, starting Main");
    if (stage.__uncaughtErrorEvents.__enabled)
    {
      try
      {
        @:privateAccess Main.main();
        GameLog.hookTrace();
        NativeOverlay.install(stage);
        #if (debug || funkin_diagnostics)
        // Asset and font probes: debug builds only, or a release built with -D funkin_diagnostics.
        probeAssets("after Main.main");
        probeText();
        #end

        stage.dispatchEvent(new openfl.events.Event(openfl.events.Event.RESIZE, false, false));

        if (stage.window.fullscreen)
        {
          stage.dispatchEvent(new openfl.events.FullScreenEvent(openfl.events.FullScreenEvent.FULL_SCREEN, false, false, true, true));
        }
      }
      catch (e:Dynamic)
      {
        report("Main.main", e);
        stage.__handleError(e);
      }
    }
    else
    {
      @:privateAccess Main.main();
      GameLog.hookTrace();
      NativeOverlay.install(stage);

      stage.dispatchEvent(new openfl.events.Event(openfl.events.Event.RESIZE, false, false));

      if (stage.window.fullscreen)
      {
        stage.dispatchEvent(new openfl.events.FullScreenEvent(openfl.events.FullScreenEvent.FULL_SCREEN, false, false, true, true));
      }
    }
  }

  @:noCompletion @:dox(hide) public static function __init__()
  {
    step("funkin: __init__, registering lime primitives");
    untyped __cpp__("lime_register_prims()");
    untyped __cpp__("::lime::_internal::backend::native::NativeCFFI_obj::__boot()");
    step("funkin: lime primitives registered, NativeCFFI loaded");
    var init = lime.app.Application;
  }
}
