package hxvlc.util;

class Handle
{
  public static var initialized(default, null):Bool = false;

  public static function init(?options:Array<String>):Bool
  {
    initialized = true;
    return true;
  }

  public static function initAsync(?finishCallback:Bool->Void):Void
  {
    initialized = true;
    if (finishCallback != null) finishCallback(true);
  }
}
