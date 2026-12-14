$ErrorActionPreference = "Stop"

$Root    = "S:\KSOFCC\FridayNative"
$Lime    = "$Root\third_party\lime"
$Hxcpp   = "$Root\third_party\hxcpp"
$Backend = "$Lime\project\src\backend\orbis"
$Out     = "$Root\build"
$LogOut  = "$Out\patch_lime_orbis.log"

$BackendFiles = @(
    "OrbisApplication.cpp", "OrbisApplication.h",
    "OrbisAudio.cpp", "OrbisAudioExt.c", "OrbisVideo.cpp",
    "OrbisGpu.cpp", "OrbisGpu.h",
    "OrbisImage.cpp",
    "OrbisInput.cpp", "OrbisInput.h",
    "OrbisLog.h",
    "OrbisPlatform.cpp",
    "OrbisShaders.cpp", "OrbisShaders.h",
    "OrbisText.h",
    "OrbisWindow.cpp", "OrbisWindow.h",
    "stb_image.h", "stb_image_write.h"
)
$Stb = "$Root\third_party\stb"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
"" | Out-File -FilePath $LogOut -Encoding utf8

function Note($text) {
    Write-Host $text
    $text | Out-File -FilePath $LogOut -Append -Encoding utf8
}

function RunGit([string]$repo, [string[]]$arguments, [switch]$AllowFail) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & git.exe -C $repo @arguments 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    ("> git -C $repo " + ($arguments -join " ")) | Out-File -FilePath $LogOut -Append -Encoding utf8
    $output | Out-File -FilePath $LogOut -Append -Encoding utf8
    if ($code -ne 0 -and -not $AllowFail) { throw "Failed: git $($arguments -join ' ') (exit code $code). Log: $LogOut" }
    return $output
}

function Patch([string]$path, [string]$label, [string]$pattern, [string]$replacement, [string]$marker) {
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.Contains($marker)) {
        Note "  $label : already applied"
        return
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $regex = New-Object System.Text.RegularExpressions.Regex($pattern)
    if (-not $regex.IsMatch($text)) { throw "$label : pattern not found in $path" }
    $value = $replacement.Replace("{NL}", $nl)
    $text = $regex.Replace($text, [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + $value }, 1)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied"
}

function CommitAll([string]$repo, [string]$message) {
    RunGit $repo @("add", "-A") | Out-Null
    $staged = @(RunGit $repo @("diff", "--cached", "--name-only") | Where-Object { $_ })
    if ($staged.Count -eq 0) {
        Note "  nothing new to commit"
        return
    }
    $identity = @()
    $name = RunGit $repo @("config", "user.name") -AllowFail | Select-Object -First 1
    if (-not $name) { $identity = @("-c", "user.name=Funkin Native", "-c", "user.email=funkin-native@localhost") }
    RunGit $repo ($identity + @("commit", "-m", $message)) | Out-Null
    Note ("  committed: " + ($staged -join ", "))
}

foreach ($repo in @($Lime, $Hxcpp)) {
    $branch = RunGit $repo @("rev-parse", "--abbrev-ref", "HEAD") | Select-Object -First 1
    if ($branch -ne "orbis") { throw "$repo is on branch '$branch', expected 'orbis'" }
}

Note "[stb] image decoder sources"
if (-not (Test-Path -LiteralPath "$Stb\stb_image.h")) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $env:GIT_TERMINAL_PROMPT = "0"
    & git.exe clone --depth 1 https://github.com/nothings/stb.git $Stb 2>&1 | ForEach-Object { "$_" } | Out-File -FilePath $LogOut -Append -Encoding utf8
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    if ($code -ne 0 -or -not (Test-Path -LiteralPath "$Stb\stb_image.h")) { throw "Could not clone https://github.com/nothings/stb.git into $Stb. Log: $LogOut" }
}
Note ("  stb commit " + (RunGit $Stb @("rev-parse", "--short", "HEAD") | Select-Object -First 1))
foreach ($name in @("stb_image.h", "stb_image_write.h")) {
    Copy-Item -Force -LiteralPath "$Stb\$name" -Destination "$Backend\$name"
}
Note "  stb_image.h and stb_image_write.h copied to the backend"

Note "[lime] backend files in project\src\backend\orbis"
$missing = @($BackendFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Backend $_)) })
if ($missing.Count -gt 0) { throw ("Missing in ${Backend}: " + ($missing -join ", ")) }
Note ("  {0} files present" -f $BackendFiles.Count)

Note "[lime] project\Build.xml"
$build = "$Lime\project\Build.xml"
Patch $build "LIME_SDL off for orbis" '()<set name="LIME_SDL" value="1" />' '<set name="LIME_SDL" value="1" unless="orbis" /><!-- orbis:sdl -->' 'orbis:sdl'
Patch $build "GLES2 for orbis" '()<compilerflag value="-DLIME_OPENGL_GLES2" if="android \|\| iphone" />' '<compilerflag value="-DLIME_OPENGL_GLES2" if="android || iphone || orbis" /><!-- orbis:gles2 -->' 'orbis:gles2'
Patch $build "Orbis backend files" '(<file name="src/ExternalInterface.cpp" />)' '{NL}		<section if="orbis"><!-- orbis:backend -->{NL}			<compilerflag value="-DLIME_ORBIS" />{NL}			<file name="src/backend/orbis/OrbisApplication.cpp" />{NL}			<file name="src/backend/orbis/OrbisGpu.cpp" />{NL}			<file name="src/backend/orbis/OrbisImage.cpp" />{NL}			<file name="src/backend/orbis/OrbisInput.cpp" />{NL}			<file name="src/backend/orbis/OrbisPlatform.cpp" />{NL}			<file name="src/backend/orbis/OrbisWindow.cpp" />{NL}		</section>' 'orbis:backend'

Patch $build "Orbis audio files" '()<file name="src/backend/orbis/OrbisApplication\.cpp" />' '<file name="src/backend/orbis/OrbisApplication.cpp" />{NL}			<file name="src/backend/orbis/OrbisAudio.cpp" />{NL}			<file name="src/backend/orbis/OrbisAudioExt.c" /><!-- orbis:audio -->' 'orbis:audio'
Patch $build "Orbis video file" '()<file name="src/backend/orbis/OrbisAudioExt\.c" /><!-- orbis:audio -->' '<file name="src/backend/orbis/OrbisAudioExt.c" /><!-- orbis:audio -->{NL}			<file name="src/backend/orbis/OrbisVideo.cpp" /><!-- orbis:video -->' 'orbis:video'
Patch $build "OpenAL API on orbis" '()<set name="LIME_OPENAL" value="1" if="windows \|\| linux \|\| mac \|\| android \|\| iphone" />' '<set name="LIME_OPENAL" value="1" if="windows || linux || mac || android || iphone || orbis" /><!-- orbis:openal -->' 'orbis:openal'
Patch $build "no OpenAL Soft on orbis" '()<files id="native-toolkit-openal" if="LIME_OPENAL" />' '<files id="native-toolkit-openal" if="LIME_OPENAL" unless="orbis" /><!-- orbis:no-openal-soft -->' 'orbis:no-openal-soft'
Patch $build "Orbis shader cache file" '()<file name="src/backend/orbis/OrbisPlatform.cpp" />' '<file name="src/backend/orbis/OrbisPlatform.cpp" />{NL}			<file name="src/backend/orbis/OrbisShaders.cpp" /><!-- orbis:shaders -->' 'orbis:shaders'

$replaced = @(
    "src/system/Clipboard.cpp", "src/system/Mutex.cpp", "src/system/System.cpp",
    "src/ui/Cursor.cpp", "src/ui/FileDialog.cpp", "src/ui/Gamepad.cpp", "src/ui/Joystick.cpp",
    "src/ui/KeyCode.cpp", "src/ui/Touch.cpp", "src/utils/File.cpp"
)
foreach ($file in $replaced) {
    $escaped = [regex]::Escape("<file name=`"$file`" />")
    Patch $build "skip $file on orbis" "()$escaped" "<file name=`"$file`" unless=`"orbis`" /><!-- orbis:skip:$file -->" "orbis:skip:$file"
}

Note "[lime] project\lib\glad-files.xml"
$glad = "$Lime\project\lib\glad-files.xml"
Patch $glad "gles2.c for orbis" '()<file name="\$\{NATIVE_TOOLKIT_PATH\}/glad/src/gles2.c" if="android \|\| rpi" />' '<file name="${NATIVE_TOOLKIT_PATH}/glad/src/gles2.c" if="android || rpi || orbis" /><!-- orbis:glad -->' 'orbis:glad'

Note "[lime] OpenGLBindings.cpp"
$gl = "$Lime\project\src\bindings\opengl\OpenGLBindings.cpp"
Patch $gl "SDL include guarded" '()#include <SDL3/SDL\.h>' '#ifdef LIME_ORBIS // orbis:include{NL}#include "../../backend/orbis/OrbisGpu.h"{NL}#else{NL}#include <SDL3/SDL.h>{NL}#endif' 'orbis:include'
Patch $gl "GLES2 loader" '(#ifdef LIME_OPENGL_GLES2\r?\n)(?=\s*gladLoadGLES2\(\(GLADloadfunc\)SDL_GL_GetProcAddress\);)' '#ifdef LIME_ORBIS // orbis:loader{NL}			gladLoadGLES2((GLADloadfunc)lime::orbis::GpuGetProcAddress);{NL}#else{NL}' 'orbis:loader'
$text = [System.IO.File]::ReadAllText($gl)
$nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
$loaderEnd = '(?<=gladLoadGLES2\(\(GLADloadfunc\)SDL_GL_GetProcAddress\);)(\r?\n#endif)'
if (-not $text.Contains("orbis:loader-end")) {
    $endRegex = New-Object System.Text.RegularExpressions.Regex($loaderEnd)
    if (-not $endRegex.IsMatch($text)) { throw "OpenGLBindings.cpp: end of the GLES2 loader block not found" }
    $text = $endRegex.Replace($text, "$nl#endif // orbis:loader-end`$1", 1)
    [System.IO.File]::WriteAllText($gl, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  GLES2 loader end : applied"
} else {
    Note "  GLES2 loader end : already applied"
}

Note "[lime] Haxe side"
$dm = "$Lime\src\lime\_internal\macros\DefineMacro.hx"
$dmText = [System.IO.File]::ReadAllText($dm)
$oldGuard = 'if (!Context.defined("orbis")) Compiler.define("lime-openal"); // orbis:no-openal'
if ($dmText.Contains($oldGuard)) {
    $dmText = $dmText.Replace($oldGuard, 'Compiler.define("lime-openal"); // orbis:openal-define')
    [System.IO.File]::WriteAllText($dm, $dmText, (New-Object System.Text.UTF8Encoding($false)))
    Note "  lime-openal define restored for orbis : applied"
} else {
    Note "  lime-openal define restored for orbis : nothing to undo"
}
$cffi = "$Lime\src\lime\system\CFFI.hx"
Patch $cffi "static CFFI loading on orbis" '()#if \(cpp && \(iphone \|\| android \|\| static_link\)\)' '// orbis:cffi-static{NL}			#if (cpp && (iphone || android || static_link || orbis))' 'orbis:cffi-static'
$sys = "$Lime\src\lime\system\System.hx"
Patch $sys "fixed PS4 display description" '(public static function getDisplay\(id:Int\):Display\s*\{)' '{NL}		#if orbis // orbis:display{NL}		var mode = new DisplayMode(1920, 1080, 60, lime.graphics.PixelFormat.RGBA32);{NL}		var display = new Display();{NL}		display.id = 0;{NL}		display.name = "PlayStation 4";{NL}		display.bounds = new lime.math.Rectangle(0, 0, 1920, 1080);{NL}		display.safeArea = new lime.math.Rectangle(0, 0, 1920, 1080);{NL}		display.dpi = 96;{NL}		display.orientation = LANDSCAPE;{NL}		display.supportedModes = [mode];{NL}		display.currentMode = mode;{NL}		return display;{NL}		#end' 'orbis:display'
$nw = "$Lime\src\lime\_internal\backend\native\NativeWindow.hx"
Patch $nw "window display is always the PS4 display" '(public function getDisplay\(\):Display\s*\{)' '{NL}		#if orbis return lime.system.System.getDisplay(0); #end // orbis:window-display' 'orbis:window-display'

Note "[lime] OpenGLBindings.cpp shader cache hooks"
Patch $gl "shader cache include" '()#include "\.\./\.\./backend/orbis/OrbisGpu\.h"' '#include "../../backend/orbis/OrbisGpu.h"{NL}#include "../../backend/orbis/OrbisShaders.h" // orbis:shader-include' 'orbis:shader-include'
Patch $gl "glShaderSource through the cache" '(void lime_gl_shader_source\(int handle, HxString source\)\s*\{\s*)glShaderSource\(handle, 1, &source\.__s, 0\);' '{NL}#ifdef LIME_ORBIS // orbis:shader-source{NL}		lime::orbis::ShaderSource(handle, source.__s);{NL}#else{NL}		glShaderSource(handle, 1, &source.__s, 0);{NL}#endif' 'orbis:shader-source'
Patch $gl "shader source as UTF-8" '()lime::orbis::ShaderSource\(handle, source\.__s\);' 'lime::orbis::ShaderSource(handle, hxs_utf8(source, 0)); // orbis:shader-utf8' 'orbis:shader-utf8'
Patch $gl "glCompileShader through the cache" '(void lime_gl_compile_shader\(int shader\)\s*\{\s*)glCompileShader\(shader\);' '{NL}#ifdef LIME_ORBIS // orbis:shader-compile{NL}		lime::orbis::CompileShader(shader);{NL}#else{NL}		glCompileShader(shader);{NL}#endif' 'orbis:shader-compile'
Patch $gl "shader status from the cache" '(int lime_gl_get_shaderi\(int shader, int pname\)\s*\{\s*)GLint params = 0;' '{NL}#ifdef LIME_ORBIS // orbis:shader-status{NL}		int orbisValue = 0;{NL}		if (lime::orbis::ShaderParameter(shader, pname, &orbisValue)){NL}			return orbisValue;{NL}#endif{NL}		GLint params = 0;' 'orbis:shader-status'
Patch $gl "shader log from the cache" '(value lime_gl_get_shader_info_log\(int handle\)\s*\{\s*)GLuint shader = handle;' '{NL}#ifdef LIME_ORBIS // orbis:shader-log{NL}		if (const char *orbisLog = lime::orbis::ShaderInfoLog(handle)){NL}			return alloc_string(orbisLog);{NL}#endif{NL}		GLuint shader = handle;' 'orbis:shader-log'
Patch $gl "shader delete clears the cache state" '(void lime_gl_delete_shader\(int shader\)\s*\{\s*)glDeleteShader\(shader\);' '{NL}#ifdef LIME_ORBIS // orbis:shader-delete{NL}		lime::orbis::ForgetShader(shader);{NL}#endif{NL}		glDeleteShader(shader);' 'orbis:shader-delete'
$text = [System.IO.File]::ReadAllText($gl)
if ($text.Contains("orbis:default-framebuffer")) {
    Note "  default framebuffer is the presenter target : already applied"
} else {
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $fbRegex = New-Object System.Text.RegularExpressions.Regex('(?<head>(?<!hl_)\blime_gl_bind_framebuffer\s*\(\s*(?:int|GLenum|unsigned int|value)\s+\w+\s*,\s*(?:int|GLuint|unsigned int|value)\s+(?<fb>\w+)\s*\)\s*\{)')
    $match = $fbRegex.Match($text)
    if (-not $match.Success) {
        Note "  lines mentioning bind_framebuffer:"
        $text -split "`r?`n" | Select-String -Pattern 'bind_framebuffer' -Context 0,4 | ForEach-Object { Note ("    " + ($_.ToString() -replace "`r?`n", " | ")) }
        throw "default framebuffer is the presenter target : lime_gl_bind_framebuffer not found in $gl"
    }
    $fb = $match.Groups["fb"].Value
    $hook = "$nl#ifdef LIME_ORBIS // orbis:default-framebuffer$nl		if ($fb == 0)$nl			$fb = (int)lime::orbis::GpuDefaultFramebuffer();$nl#endif"
    $text = $text.Substring(0, $match.Index + $match.Length) + $hook + $text.Substring($match.Index + $match.Length)
    [System.IO.File]::WriteAllText($gl, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  default framebuffer is the presenter target : applied (parameter '$fb')"
}

function HookStart([string]$path, [string]$label, [string]$function, [int]$params, [string]$template, [string]$marker) {
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.Contains($marker)) {
        Note "  $label : already applied"
        return
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $param = '\s*(?:int|GLenum|GLuint|unsigned int|value)\s+(\w+)\s*'
    $list = (@($param) * $params) -join ','
    $regex = New-Object System.Text.RegularExpressions.Regex("(?<![\w])$function\s*\($list\)\s*\{")
    $match = $regex.Match($text)
    if (-not $match.Success) {
        Note "  lines mentioning ${function}:"
        $text -split "`r?`n" | Select-String -SimpleMatch $function -Context 0,3 | ForEach-Object { Note ("    " + ($_.ToString() -replace "`r?`n", " | ")) }
        throw "$label : $function not found in $path"
    }
    $code = $template
    for ($k = 1; $k -le $params; $k++) { $code = $code.Replace("{P$k}", $match.Groups[$k].Value) }
    $code = $code.Replace("{NL}", $nl)
    $text = $text.Substring(0, $match.Index + $match.Length) + $nl + $code + $text.Substring($match.Index + $match.Length)
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    Note "  $label : applied"
}

Note "[lime] OpenGLBindings.cpp program hooks for missing shaders"
HookStart $gl "attach shader is tracked" "lime_gl_attach_shader" 2 '#ifdef LIME_ORBIS // orbis:attach-shader{NL}		lime::orbis::AttachShader({P1}, {P2});{NL}#endif' 'orbis:attach-shader'
HookStart $gl "link status with missing shaders" "lime_gl_get_programi" 2 '#ifdef LIME_ORBIS // orbis:program-status{NL}		int orbisProgramValue = 0;{NL}		if (lime::orbis::ProgramParameter({P1}, {P2}, &orbisProgramValue)){NL}			return orbisProgramValue;{NL}#endif' 'orbis:program-status'
HookStart $gl "deleted programs are forgotten" "lime_gl_delete_program" 1 '#ifdef LIME_ORBIS // orbis:delete-program{NL}		lime::orbis::ForgetProgram({P1});{NL}#endif' 'orbis:delete-program'

Note "[lime] OpenGLBindings.cpp texture memory accounting"
Patch $gl "texture uploads are tracked" '(glTexImage2D\(target, level, internalformat, width, height, border, format, type, \(void \*\)\(uintptr_t\)data\);)' '{NL}#ifdef LIME_ORBIS // orbis:texture-image{NL}		lime::orbis::GpuTextureImage(target, level, width, height, format, type);{NL}#endif' 'orbis:texture-image'
HookStart $gl "deleted textures are forgotten" "lime_gl_delete_texture" 1 '#ifdef LIME_ORBIS // orbis:texture-delete{NL}		lime::orbis::GpuTextureDeleted({P1});{NL}#endif' 'orbis:texture-delete'
Patch $gl "collected textures are forgotten" '(case TYPE_TEXTURE:[ \t]*\r?\n)' '#ifdef LIME_ORBIS // orbis:texture-gc{NL}						lime::orbis::GpuTextureDeleted(id);{NL}#endif{NL}' 'orbis:texture-gc'
Patch $gl "texture upload errors start clean" '()(?=glTexImage2D\(target, level, internalformat, width, height, border, format, type, \(void \*\)\(uintptr_t\)data\);)' '#ifdef LIME_ORBIS // orbis:texture-clear{NL}		lime::orbis::GpuTextureBegin();{NL}#endif{NL}		' 'orbis:texture-clear'
Patch $gl "uploads that run out of video memory are retried" '(glTexImage2D\(target, level, internalformat, width, height, border, format, type, \(void \*\)\(uintptr_t\)data\);[ \t]*\r?\n)(?=#ifdef LIME_ORBIS // orbis:texture-image)' '#ifdef LIME_ORBIS // orbis:texture-retry{NL}		lime::orbis::GpuTextureRetry(target, level, internalformat, width, height, border, format, type, (const void *)(uintptr_t)data);{NL}#endif{NL}' 'orbis:texture-retry'
Patch $gl "scaled textures get scaled sub-image updates" '()(?=glTexSubImage2D\(target, level, xoffset, yoffset, width, height, format, type, \(void \*\)\(uintptr_t\)data\);)' '#ifdef LIME_ORBIS // orbis:texture-subimage{NL}		if (!lime::orbis::GpuTextureSubImage(target, level, xoffset, yoffset, width, height, format, type, (const void *)(uintptr_t)data)){NL}#endif{NL}		' 'orbis:texture-subimage'

Note "[lime] OpenGLBindings.cpp programs built from missing shaders"
Patch $gl "incomplete programs are not bound" '(void lime_gl_use_program\(int handle\)\s*\{\s*)glUseProgram\(handle\);' '{NL}#ifdef LIME_ORBIS // orbis:use-program{NL}		glUseProgram(lime::orbis::UseProgram(handle));{NL}#else{NL}		glUseProgram(handle);{NL}#endif' 'orbis:use-program'
HookStart $gl "draws with an incomplete program are skipped" "lime_gl_draw_arrays" 3 '#ifdef LIME_ORBIS // orbis:draw-arrays{NL}		if (lime::orbis::DrawSkipped()){NL}			return;{NL}#endif' 'orbis:draw-arrays'
Patch $gl "indexed draws with an incomplete program are skipped" '(void lime_gl_draw_elements\(int mode, int count, int type, double offset\)\s*\{)' '{NL}#ifdef LIME_ORBIS // orbis:draw-elements{NL}		if (lime::orbis::DrawSkipped()){NL}			return;{NL}#endif' 'orbis:draw-elements'

Note "[lime] OrbisApplication.cpp OpenAL primitives"
$app = "$Backend\OrbisApplication.cpp"
Patch $app "OpenAL primitives declaration" '()#include "OrbisShaders\.h"' '#include "OrbisShaders.h"{NL}{NL}#ifdef LIME_OPENAL // orbis:openal-prims-decl{NL}extern "C" int lime_openal_register_prims();{NL}#endif' 'orbis:openal-prims-decl'
Patch $app "OpenAL primitives kept in the link" '()(?=\r?\n\s*ORBIS_INFO\("OrbisApplication created"\);)' '{NL}#ifdef LIME_OPENAL // orbis:openal-prims-call{NL}		lime_openal_register_prims();{NL}#endif' 'orbis:openal-prims-call'

Note "[lime] ExternalInterface.cpp wide strings"
$ei = "$Lime\project\src\ExternalInterface.cpp"
Patch $ei "wide strings encoded as UTF-8" '(\r?\n)(?=namespace lime\s*\{)' '#if defined(LIME_ORBIS) || defined(__ORBIS__) // orbis:wide-strings{NL}#include "backend/orbis/OrbisText.h"{NL}#undef alloc_wstring{NL}#undef alloc_wstring_len{NL}#define alloc_wstring(text) ::lime::orbis::WideToValue(text){NL}#define alloc_wstring_len(text, length) ::lime::orbis::WideToValue(text, length){NL}#endif{NL}{NL}' 'orbis:wide-strings'

CommitAll $Lime "Orbis: backend, build configuration, GLES2 loader, Haxe defines, image decoding, shader cache, VideoOut presenter"

Note "[hxcpp] toolchain\orbis-toolchain.xml"
$tc = "$Hxcpp\toolchain\orbis-toolchain.xml"
Patch $tc "C++20 and warnings" '()<cppflag value="-std=gnu\+\+17"/>' '<cppflag value="-std=gnu++17" unless="HXCPP_CPP20"/>{NL}  <cppflag value="-std=gnu++20" if="HXCPP_CPP20"/>{NL}  <cppflag value="-Wno-invalid-offsetof"/>{NL}  <!-- orbis:cpp20 -->' 'orbis:cpp20'
Patch $tc "pad and user service libraries" '()<lib name="-lScePigletv2VSH"/>' '<lib name="-lScePigletv2VSH"/>{NL}  <lib name="-lScePad"/>{NL}  <lib name="-lSceUserService"/>{NL}  <!-- orbis:input-libs -->' 'orbis:input-libs'
Patch $tc "C++ libc compatibility" '()<!-- orbis:cpp20 -->' '<!-- orbis:cpp20 -->{NL}  <cppflag value="-include"/>{NL}  <cppflag value="stdlib.h"/>{NL}  <cppflag value="-Wno-return-type-c-linkage"/>{NL}  <!-- orbis:cxx-compat -->' 'orbis:cxx-compat'
Patch $tc "static primitive registry" '()<flag value="-DHXCPP_M64"/>' '<flag value="-DHXCPP_M64"/>{NL}  <flag value="-DSTATIC_LINK"/><!-- orbis:static-prims -->' 'orbis:static-prims'
Patch $tc "mbedtls entropy and warnings" '()<!-- orbis:static-prims -->' '<!-- orbis:static-prims -->{NL}  <flag value="-DMBEDTLS_NO_PLATFORM_ENTROPY"/>{NL}  <cppflag value="-Wno-parentheses-equality"/>{NL}  <!-- orbis:mbedtls -->' 'orbis:mbedtls'
Patch $tc "static library response file" '()</xml>\s*$' '<linker id="static_link"><!-- orbis:ar-rsp -->{NL}  <fromfile value="@" />{NL}</linker>{NL}</xml>{NL}' 'orbis:ar-rsp'
Patch $tc "VideoOut library" '()<lib name="-lScePad"/>' '<lib name="-lScePad"/>{NL}  <lib name="-lSceVideoOut"/><!-- orbis:videoout-lib -->' 'orbis:videoout-lib'
Patch $tc "AudioOut library" '()<lib name="-lSceVideoOut"/><!-- orbis:videoout-lib -->' '<lib name="-lSceVideoOut"/><!-- orbis:videoout-lib -->{NL}  <lib name="-lSceAudioOut"/><!-- orbis:audioout-lib -->' 'orbis:audioout-lib'
Patch $tc "AvPlayer library" '()<lib name="-lSceAudioOut"/><!-- orbis:audioout-lib -->' '<lib name="-lSceAudioOut"/><!-- orbis:audioout-lib -->{NL}  <lib name="-lSceAvPlayer"/><!-- orbis:avplayer-lib -->' 'orbis:avplayer-lib'
$text = [System.IO.File]::ReadAllText($tc)
$count = ([regex]::Matches($text, '<lib name="-lScePigletv2VSH"/>')).Count
if ($count -ne 1) { throw "orbis-toolchain.xml: expected one Piglet lib line, found $count" }
Note "  linker and archiver lines:"
$text -split "`r?`n" | Where-Object { $_ -match 'linker|fromfile|exe name|GCC_OLD|include name' } | ForEach-Object { Note ("    " + $_.Trim()) }

CommitAll $Hxcpp "Orbis: C++20 flag, libc compatibility, input and VideoOut libraries, static primitives, mbedtls entropy, archiver response file"

Note ""
Note "lime  HEAD: $(RunGit $Lime @('log', '-1', '--format=%h %s') | Select-Object -First 1)"
Note "hxcpp HEAD: $(RunGit $Hxcpp @('log', '-1', '--format=%h %s') | Select-Object -First 1)"
Write-Host "Log: $LogOut" -ForegroundColor Green
