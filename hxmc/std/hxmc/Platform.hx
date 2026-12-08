package hxmc;

// The target a program is compiled for, as constants the compiler folds:
// `if (Platform.os() == Platform.WINDOWS)` keeps one branch, so code for
// another system is neither compiled nor linked (a comparison folds, and &&
// or || of one first: `Platform.isAndroid() && x` is false elsewhere, x not
// even reached). The typer still types both branches, and loads what they
// name: code that must not be typed for another system goes behind #if on
// hxmc.os, defined when the build names its target (docs/hxmc.md,
// "Reachability"). Plain values, safe anywhere: GC code, kernels. hxmc.unsafe's
// Mem.os, arm, target and platform are their former names (deprecated).
// (a class of extern functions, not an extern class: Eval runs no macro
// of an extern class, and Haxe makes a class with a macro no extern in the
// macro context, upstream issue #2015)
class Platform {
	public static inline var LINUX = 0;
	public static inline var MACOS = 1;
	public static inline var WINDOWS = 2;
	public static inline var WASI = 3;

	// LINUX, MACOS, WINDOWS or WASI (WebAssembly); Android is LINUX (isAndroid())
	public extern static function os():Int;

	// arm64
	public extern static function arm():Bool;

	// the target: one of PlatformTarget's, compared with == (not ordered:
	// a group of targets is a predicate below, which names what it means)
	public extern static function target():PlatformTarget;

	// android-x86_64 and android-arm64 (Bionic; os() is LINUX)
	public static inline function isAndroid():Bool
		return target() == PlatformTarget.ANDROID_X86_64 || target() == PlatformTarget.ANDROID_ARM64;

	// Linux with the system's glibc, linked dynamically (-D hxmc.libc=glibc)
	public static inline function isGlibc():Bool
		return target() == PlatformTarget.LINUX_X86_64_GLIBC || target() == PlatformTarget.LINUX_ARM64_GLIBC;

	// Linux's default: a static executable with musl's members
	public static inline function isMusl():Bool
		return target() == PlatformTarget.LINUX_X86_64 || target() == PlatformTarget.LINUX_ARM64;

	// the Apple platform where os() is MACOS: 0 macOS, 1 iOS, 2 the iOS
	// simulator, 3 Mac Catalyst (target() is macOS's)
	public extern static function apple():Int;

	// whether the system has what a declaration needs, named, not called:
	// `if (Platform.supports(view.setPreferredFrameRateRange))`, a method, a
	// property, a class, a static, an enum constant. Its @:hxmc.available
	// (and its class's) give the versions: true where the deployment target
	// has them or the platform is not listed (and on every system but
	// Apple's), a constant the test folds; else asked of the system. In its
	// then-branch (and `&&`, `!`, `||`, an early return) what needs no
	// more may be used. True, with a warning, for a declaration without
	// @:hxmc.available (docs/interop.md, "Availability"). A macro:
	// hxmc.Supports
	public static macro function supports(declaration:haxe.macro.Expr):haxe.macro.Expr
		return hxmc.Supports.expand(declaration);

	// (supports: the versions of macOS, iOS and Mac Catalyst it needs)
	private extern static function atLeast(macos:Int, ios:Int, maccatalyst:Int):Bool;
}

// Platform.target()'s values (the compiler's: MirBuild.targetCode). Opaque:
// no conversion to Int and no order, so a test names the targets it means
// (== of one, or a predicate of Platform) and a new target matches none of
// the old tests by accident. (Not hxmc.Target: the compiler has a class of
// that name.)
enum abstract PlatformTarget(Int) {
	var LINUX_X86_64 = 0;
	var LINUX_ARM64 = 1;
	var MACOS_X86_64 = 2;
	var MACOS_ARM64 = 3;
	var WINDOWS_X86_64 = 4;
	var WINDOWS_ARM64 = 5;
	var WASM32_WASI = 6;
	var LINUX_X86_64_GLIBC = 7;
	var LINUX_ARM64_GLIBC = 8;
	var ANDROID_X86_64 = 9;
	var ANDROID_ARM64 = 10;
}
