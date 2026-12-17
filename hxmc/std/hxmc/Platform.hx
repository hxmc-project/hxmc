package hxmc;

// The target a program is compiled for, as constants the compiler folds:
// `if (Platform.is(WINDOWS))` keeps one branch, so code for another system
// is neither compiled nor linked (a comparison folds, and && or || of one
// first: `Platform.isAndroid() && x` is false elsewhere, x not even reached;
// and a switch on os(), arch() or current() keeps one case). The typer still types both branches, and loads what they
// name: code that must not be typed for another system goes behind #if on
// hxmc.os, defined when the build names its target (docs/hxmc.md,
// "Reachability"). Plain values, safe anywhere: GC code, kernels. hxmc.unsafe's
// Mem.os, arm, target and platform are their former forms (deprecated).
// (a class of extern functions, not an extern class: Eval runs no macro
// of an extern class, and Haxe makes a class with a macro no extern in the
// macro context, upstream issue #2015)
class Platform {
	// the system: LINUX, MACOS, WINDOWS or WASI (WebAssembly); Android is
	// LINUX (isAndroid())
	public extern static function os():PlatformOs;

	// the architecture: X64, ARM64 or WASM32
	public extern static function arch():PlatformArch;

	// the target, one of PlatformTarget's
	public extern static function current():PlatformTarget;

	// whether the program is compiled for this system, architecture or
	// target: `Platform.is(WINDOWS)`, `Platform.is(ARM64)`,
	// `Platform.is(ANDROID_ARM64)`
	public extern static overload inline function is(v:PlatformOs):Bool
		return os() == v;

	public extern static overload inline function is(v:PlatformArch):Bool
		return arch() == v;

	public extern static overload inline function is(v:PlatformTarget):Bool
		return current() == v;

	// android-x86_64 and android-arm64 (Bionic; os() is LINUX)
	public static inline function isAndroid():Bool
		return is(ANDROID_X86_64) || is(ANDROID_ARM64);

	// Linux with the system's glibc, linked dynamically (-D hxmc.libc=glibc)
	public static inline function isGlibc():Bool
		return is(LINUX_X86_64_GLIBC) || is(LINUX_ARM64_GLIBC);

	// Linux's default: a static executable with musl's members
	public static inline function isMusl():Bool
		return is(LINUX_X86_64) || is(LINUX_ARM64);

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

// The values of Platform.os(), arch() and current() (the compiler's:
// Abi.osCode, Abi.archCode, MirBuild.targetCode). Opaque: no conversion to
// Int and no order, so a test names what it means (Platform.is(), a switch,
// or a predicate of Platform) and a new value matches none of the old tests
// by accident. (Not hxmc.Target: the compiler has a class of that name.)
enum abstract PlatformOs(Int) {
	var LINUX = 0;
	var MACOS = 1;
	var WINDOWS = 2;
	var WASI = 3;
}

enum abstract PlatformArch(Int) {
	var X64 = 0;
	var ARM64 = 1;
	var WASM32 = 2;
}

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
