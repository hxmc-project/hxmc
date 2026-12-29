package hxmc.neko;

import hxmc.I64;
import hxmc.neko.Value;
import hxmc.unsafe.*;

// The primitives of ndlls, as Neko's load.c finds them: `lib.ndll` on the
// module path, opened once, its `name__N` (`name__MULT`) the address of the
// primitive. Only hxcpp's CFFI libraries load (their hx_set_loader given
// Cffi's API); a library written against neko.h reads Neko's own value layout
// and libneko, which this VM has not. A static executable (Linux's default,
// musl) loads none: libraries need the glibc mode (-D hxmc.libc=glibc).
@:hxmc.unsafe(gc)
class Ndll {
	static final lock = new sys.thread.Mutex();
	static final libs:Map<String, Lib> = new Map();

	// the primitive name@lib of nargs arguments (-1: any), null when the
	// library has no such primitive; fails when the library does not load
	public static function find(path:NValue, lib:String, name:String, nargs:Int):Null<NFun> {
		var file = Loader.selectFile(path, lib, ".ndll");
		if (canLoad()) return load(file, lib, name, nargs);
		throw VM.failure("Failed to load library : " + file + " (this neko is a static executable: loading ndlls needs a dynamically linked one, -D hxmc.libc=glibc on Linux)", "load.c", 237);
	}

	static function load(file:String, lib:String, name:String, nargs:Int):Null<NFun> {
		lock.acquire();
		var l = try open(file) catch (e:Dynamic) {
			lock.release();
			throw e;
		}
		lock.release();
		// (NekoInit's: the constructors of Haxe's String and Array, kept here;
		// the library's own would open libneko)
		if (name == "neko_init" && nargs == 5)
			return NFun.primitive(lib + "@neko_init", 5, (vm, a) -> {
				Cffi.newString = a[0];
				Cffi.newArray = a[1];
				return null;
			});
		var sym = Arena.scopedValue(a -> Posix.dlsym(l.handle, a.cstring(name + (nargs == -1 ? "__MULT" : "__" + nargs))));
		if (sym.isNull()) return null;
		var p = new NdllPrim(Cffi.Call.call0(sym), nargs);
		return NFun.primitive(lib + "@" + name, nargs, p.call);
	}

	// whether this executable loads shared libraries: macOS, Linux in the
	// glibc mode, Android (a constant: the rest is not linked elsewhere, as a
	// static musl executable has no dlopen); Windows' LoadLibrary is not done
	static inline function canLoad():Bool
		return Platform.os() == Platform.MACOS || Platform.target() == 7 || Platform.target() == 8 || Platform.target() >= 9;

	// (the lock held)
	static function open(file:String):Lib {
		var l = libs.get(file);
		if (l != null) return l;
		var h = Arena.scopedValue(a -> Posix.dlopen(a.cstring(file), 1)); // RTLD_LAZY
		if (h.isNull()) {
			var err = Posix.dlerror();
			throw VM.failure("Failed to load library : " + file + " (" + (err.isNull() ? "" : cstring(err)) + ")", "load.c", 237);
		}
		var setLoader = Posix.dlsym(h, Mem.cstr("hx_set_loader"));
		if (setLoader.isNull())
			throw VM.failure("Failed to load library : " + file + " (not an hxcpp CFFI library: ndlls written against neko.h are not supported)", "load.c", 237);
		Cffi.Call.setLoader(setLoader, Cffi.resolver());
		if (Cffi.fflush.isNull()) Cffi.fflush = Posix.dlsym(Posix.dlopen(Ptr.nil(), 1), Mem.cstr("fflush"));
		l = new Lib(h);
		libs.set(file, l);
		var entry = Posix.dlsym(h, Mem.cstr("__neko_entry_point"));
		if (!entry.isNull()) {
			var f = Cffi.Call.call0(entry);
			if (!f.isNull()) Cffi.Call.call0(f);
		}
		return l;
	}

	static function cstring(p:Ptr):String {
		var n = LibC.strlen(p).toInt();
		var b = haxe.io.Bytes.alloc(n);
		BytesPtr.copyIn(b, 0, p, n);
		return b.toString();
	}
}

@:hxmc.unsafe(gc)
class Lib {
	public final handle:Ptr;

	public function new(handle:Ptr)
		this.handle = handle;
}

// a primitive of an ndll: its address
@:hxmc.unsafe(gc)
class NdllPrim {
	final fn:Ptr;
	final nargs:Int;

	public function new(fn:Ptr, nargs:Int) {
		this.fn = fn;
		this.nargs = nargs;
	}

	public function call(vm:VM, args:haxe.ds.Vector<NValue>):NValue
		return Cffi.call(fn, nargs, args);
}
