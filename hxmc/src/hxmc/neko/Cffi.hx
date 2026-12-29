package hxmc.neko;

import haxe.io.Bytes;
import hxmc.I64;
import hxmc.neko.StdPrims.NBuf;
import hxmc.neko.Value;
import hxmc.unsafe.*;

// hxcpp's CFFI for ndlls (lime.ndll and other hxcpp libraries built for
// Neko): the library's hx_set_loader is given resolve, and from then on each
// of its val_*, alloc_* ... is one of the callbacks below, by name. What they
// do is hxcpp's Neko bridge's (include/hx/CFFINekoLoader.h), the one these
// libraries run with on Neko, over this VM's values.
//
// A `value` C holds is a handle, not an address (the collector moves
// objects): an index into the calling thread's handles, dropped when the
// primitive call that made it returns, or into the lasting ones (null, true,
// false, roots). A handle a root cell (alloc_root, val_gc_add_root) holds
// when its call returns becomes a lasting one, so what C keeps through a
// root stays valid, as hxcpp's own collector requires of these libraries.
// An abstract's handle is the same in every call, as its address is on Neko:
// a weak slot of the collector (libraries keep them without a root, lime's
// cache of Cairo objects, relying on the finalizer to forget them); its
// finalizer (val_gc) runs as a finaliser of the collector, with that handle.
//
// A string whose address C asks for (val_string, buffer_data) moves to
// native memory for good, so the address stays valid after the call, as a
// Neko string's does (lime keeps image bytes' addresses), and what C writes
// there is the VM's string. An array's elements (val_array_value) are a copy
// of handles, written back when the call returns.
// C's exceptions (val_throw, hx_fail) are Haxe throws, which leave the C
// frames as Neko's longjmp does.
@:hxmc.unsafe(gc)
class Cffi {
	// handle words: index << 12 | the thread's context << 4 | tag
	static inline var SCOPED = 2;
	static inline var LASTING = 4;
	static inline var WEAK = 6;
	// the lasting handles that are always there
	static inline var HNULL = 0;
	static inline var HFALSE = 1;
	static inline var HTRUE = 2;

	static final lock = new sys.thread.Mutex();
	static final lasting:Array<NValue> = [null, false, true];
	static final freeLasting:Array<Int> = [];
	static var sweepAt = 64;
	// root cells: native words holding a handle (alloc_root's, or C's own
	// given to val_gc_add_root), and create_root's handles
	static final cells:Array<I64> = [];
	static final rootHandles:Array<Int> = [];
	// the abstracts root cells hold, by weak slot (kept alive while one does)
	static final rootedAbs:Map<Int, NValue> = new Map();
	static final kinds:Map<String, I64> = new Map();
	// the strings whose bytes are native memory: its address (pin)
	static final natives = new haxe.ds.ObjectMap<NStr, I64>();
	static var nextKind = 1;
	static var nextCtx = 0;
	static final ctxs = new sys.thread.Tls<Ctx>();

	// what NekoInit (lime's, hxcpp's) gives the library's neko_init: the
	// constructors of Haxe's String and Array, which the library's strings
	// and arrays are made with
	public static var newString:NValue = null;
	public static var newArray:NValue = null;

	static final idA = Fields.id("__a");
	static final idS = Fields.id("__s");
	static final idLength = Fields.id("length");
	static final idPush = Fields.id("push");

	// ---- handles

	static function ctx():Ctx {
		var c = ctxs.value;
		if (c == null) {
			lock.acquire();
			var id = nextCtx++ & 0xFF;
			lock.release();
			c = new Ctx(id);
			ctxs.value = c;
		}
		return c;
	}

	static function handle(v:NValue):Ptr {
		if (v == null) return word(HNULL, LASTING, 0);
		if (Tag.isBool(v)) return word(v.asBool() ? HTRUE : HFALSE, LASTING, 0);
		var c = ctx();
		// (an abstract too, so that it lives until the call returns)
		c.vals.push(v);
		var a = abs(v);
		if (a != null) {
			if (a.slot == 0) a.slot = @:privateAccess hxmc.rt.Gc.weakNew(v.raw());
			return word(a.slot, WEAK, 0);
		}
		return word(c.vals.length - 1, SCOPED, c.id);
	}

	static inline function word(index:Int, tag:Int, ctx:Int):Ptr
		return Ptr.ofI64((index : I64) << 12 | (ctx << 4 | tag : I64));

	static function value(p:Ptr):NValue {
		var w = p.toI64();
		if (w == (0 : I64)) return null;
		var index = (w >> 12).toInt(), low = w.toInt() & 0xFFF;
		switch low & 15 {
			case SCOPED:
				var c = ctx();
				if (low >> 4 == c.id && index < c.vals.length) return c.vals[index];
			case LASTING:
				lock.acquire();
				var v = index < lasting.length ? lasting[index] : null;
				lock.release();
				return v;
			case WEAK:
				// (null once the abstract died)
				return @:privateAccess hxmc.rt.Gc.weakGet(index);
			case _:
		}
		throw VM.error("ndll: not a value (" + Std.string(w) + ")");
	}

	static function addLasting(v:NValue):Int {
		// (the lock held)
		if (freeLasting.length > 0) {
			var i = freeLasting.pop();
			lasting[i] = v;
			return i;
		}
		lasting.push(v);
		return lasting.length - 1;
	}

	// the lasting handles no root holds any more, freed (the lock held)
	static function sweep() {
		var live = [for (_ in lasting) false];
		live[HNULL] = live[HFALSE] = live[HTRUE] = true;
		inline function mark(w:I64) {
			if (w.toInt() & 15 == LASTING) {
				var i = (w >> 12).toInt();
				if (i < live.length) live[i] = true;
			}
		}
		var held = new Map<Int, Bool>();
		for (c in cells) {
			var w = Mem.getI64(Ptr.ofI64(c), 0);
			mark(w);
			if (w.toInt() & 15 == WEAK) held.set((w >> 12).toInt(), true);
		}
		for (slot in [for (s in rootedAbs.keys()) s])
			if (!held.exists(slot)) rootedAbs.remove(slot);
		for (h in rootHandles)
			live[h] = true;
		freeLasting.resize(0);
		var n = 0;
		for (i in 0...lasting.length)
			if (!live[i]) {
				lasting[i] = null;
				freeLasting.push(i);
			} else n++;
		sweepAt = n * 2 + 64;
	}

	// a primitive's call: its handles and the memory it was given live until
	// it returns or throws
	public static function call(fn:Ptr, nargs:Int, args:haxe.ds.Vector<NValue>):NValue {
		var c = ctx();
		var vals = c.vals.length, pins = c.pins.length;
		try {
			var r = switch nargs {
				case 0: Call.call0(fn);
				case 1: Call.call1(fn, handle(args[0]));
				case 2: Call.call2(fn, handle(args[0]), handle(args[1]));
				case 3: Call.call3(fn, handle(args[0]), handle(args[1]), handle(args[2]));
				case 4: Call.call4(fn, handle(args[0]), handle(args[1]), handle(args[2]), handle(args[3]));
				case 5: Call.call5(fn, handle(args[0]), handle(args[1]), handle(args[2]), handle(args[3]), handle(args[4]));
				case _:
					// (DEFINE_PRIM_MULT: an array of the arguments and their count)
					var a = temp(c, args.length * 8);
					for (i in 0...args.length)
						Mem.setPtr(a, i * 8, handle(args[i]));
					Call.callMult(fn, a, args.length);
			}
			var v = value(r);
			close(c, vals, pins);
			flush();
			return v;
		} catch (e:Dynamic) {
			close(c, vals, pins);
			flush();
			throw e;
		}
	}

	// the C library's fflush, the program's (set when the first ndll opens)
	public static var fflush:Ptr = Ptr.nil();

	// what the library wrote to the C library's stdout and stderr, out before
	// the VM's own output: on Neko both go through the C library's buffers
	static inline function flush()
		if (!fflush.isNull()) Call.fflush(fflush, Ptr.nil());

	static function close(c:Ctx, vals:Int, pins:Int) {
		// the handles of this call that root cells hold become lasting ones
		lock.acquire();
		for (cell in cells) {
			var p = Ptr.ofI64(cell), w = Mem.getI64(p, 0);
			var low = w.toInt() & 0xFFF, index = (w >> 12).toInt();
			if (low & 15 == SCOPED && low >> 4 == c.id && index >= vals && index < c.vals.length)
				Mem.setPtr(p, 0, word(addLasting(c.vals[index]), LASTING, 0));
			else if (low & 15 == WEAK && !rootedAbs.exists(index))
				rootedAbs.set(index, @:privateAccess hxmc.rt.Gc.weakGet(index));
		}
		if (lasting.length > sweepAt) sweep();
		lock.release();
		// the memory given to C for the call, written back to its array
		var i = c.pins.length;
		while (i > pins) {
			var pin = c.pins[--i];
			if (pin.arr != null)
				for (k in 0...pin.arr.length)
					pin.arr[k] = value(Mem.getPtr(pin.mem, k * 8));
			LibC.free(pin.mem);
		}
		c.pins.resize(pins);
		c.vals.resize(vals);
	}

	// native memory freed when the call returns
	static function temp(c:Ctx, size:Int):Ptr {
		var p = zeroed(size);
		c.pins.push(new Pin(p));
		return p;
	}

	// native memory C keeps (Neko's collector would free it: never freed here)
	static function zeroed(size:Int):Ptr {
		var p = LibC.malloc((size < 1 ? 1 : size : I64));
		LibC.memset(p, 0, (size : I64));
		return p;
	}

	// ---- values

	static function cstring(p:Ptr):Bytes {
		if (p.isNull()) return Bytes.alloc(0);
		return copied(p, LibC.strlen(p).toInt());
	}

	static function copied(p:Ptr, n:Int):Bytes {
		var b = Bytes.alloc(n);
		if (n > 0 && !p.isNull()) BytesPtr.copyIn(b, 0, p, n);
		return b;
	}

	// a string of the library: Haxe's String when NekoInit gave its
	// constructor, else Neko's
	static function str(b:Bytes):NValue {
		var s = new NStr(b);
		return newString == null ? (s : NValue) : VM.current().callN(newString, [s]);
	}

	// the Neko string of a value: a Neko string, a Haxe String's __s
	static function nstr(v:NValue):Null<NStr> {
		if (Tag.isString(v)) return v.asStr();
		if (Tag.isObject(v)) {
			var s = v.asObj().get(idS);
			if (Tag.isString(s)) return s.asStr();
		}
		return null;
	}

	// the Neko array of a value: a Neko array, a Haxe Array's __a
	static function narr(v:NValue):Null<NArr> {
		if (Tag.isArray(v)) return v.asArr();
		if (Tag.isObject(v)) {
			var a = v.asObj().get(idA);
			if (Tag.isArray(a)) return a.asArr();
		}
		return null;
	}

	// the address of s's bytes, NUL-terminated: from the first time, s's bytes
	// are native memory (a view of it), which stays where it is, so C may keep
	// the address (lime's lime_bytes_get_data_pointer, cairo drawing into an
	// image's bytes later) and the VM sees what C writes there. Never freed:
	// hxmc has no finalizers.
	static function pin(s:NStr):Ptr {
		lock.acquire();
		var known = natives.get(s);
		lock.release();
		if (known != null) return Ptr.ofI64(known);
		var n = s.b.length;
		var buf = IoBuffer.allocTerminated(n);
		buf.blitFromBytes(0, s.b, 0, n);
		s.b = buf.view();
		var p:Ptr = buf.ptr;
		lock.acquire();
		natives.set(s, p.toI64());
		lock.release();
		return p;
	}

	static function abs(v:NValue):Null<CAbs> {
		if (!Tag.isAbstract(v)) return null;
		var d:Dynamic = v.asAbs().data;
		return Std.isOfType(d, CAbs) ? d : null;
	}

	static function obj(v:NValue):NObj {
		if (!Tag.isObject(v)) throw VM.error("ndll: not an object");
		return v.asObj();
	}

	static function notImplemented(func:String):NekoError
		return VM.failure("NOT Implemented:" + func, "CFFINekoLoader.h", 160);

	static function number(v:NValue):Float
		return Tag.isInt(v) ? v.asInt() : Tag.isFloat(v) ? v.asFloat() : 0.0;

	// ---- the loader

	// the address of the API function `name` (CFFILoader.h's ResolveProc)
	@:hxmc.callback static function resolve(name:Ptr):Ptr {
		return switch cstring(name).toString() {
			case "val_throw": Callback.addr(val_throw);
			case "hx_error": Callback.addr(hx_error);
			case "hx_fail": Callback.addr(hx_fail);
			case "val_type": Callback.addr(val_type);
			case "val_kind": Callback.addr(val_kind);
			case "val_to_kind": Callback.addr(val_to_kind);
			case "val_data": Callback.addr(val_data);
			case "val_fun_nargs": Callback.addr(val_fun_nargs);
			case "val_bool": Callback.addr(val_bool);
			case "val_int": Callback.addr(val_int);
			case "val_float": Callback.addr(val_float);
			case "val_number": Callback.addr(val_number);
			case "alloc_null": Callback.addr(alloc_null);
			case "alloc_bool": Callback.addr(alloc_bool);
			case "alloc_int": Callback.addr(alloc_int);
			case "alloc_float": Callback.addr(alloc_float);
			case "alloc_empty_object": Callback.addr(alloc_empty_object);
			case "alloc_abstract": Callback.addr(alloc_abstract);
			case "create_abstract": Callback.addr(create_abstract);
			case "free_abstract": Callback.addr(free_abstract);
			case "alloc_best_int": Callback.addr(alloc_best_int);
			case "alloc_int32": Callback.addr(alloc_int32);
			case "val_strlen": Callback.addr(val_strlen);
			case "alloc_string": Callback.addr(alloc_string);
			case "alloc_string_len": Callback.addr(alloc_string_len);
			case "alloc_wstring_len": Callback.addr(alloc_wstring_len);
			case "val_wstring": Callback.addr(val_wstring);
			case "val_string": Callback.addr(val_string);
			case "val_dup_wstring": Callback.addr(val_dup_wstring);
			case "val_dup_string": Callback.addr(val_dup_string);
			case "alloc_string_data": Callback.addr(alloc_string_data);
			case "alloc_raw_string": Callback.addr(alloc_raw_string);
			case "alloc_array": Callback.addr(alloc_array);
			case "val_array_size": Callback.addr(val_array_size);
			case "val_array_set_size": Callback.addr(val_array_set_size);
			case "val_array_i": Callback.addr(val_array_i);
			case "val_array_set_i": Callback.addr(val_array_set_i);
			case "val_array_push": Callback.addr(val_array_push);
			case "val_array_value": Callback.addr(val_array_value);
			// (direct storage of a typed array: none on Neko, the library's
			// slow path)
			case "val_array_bool" | "val_array_int" | "val_array_double" | "val_array_float": Callback.addr(none);
			case "alloc_buffer": Callback.addr(alloc_buffer);
			case "alloc_buffer_len": Callback.addr(alloc_buffer_len);
			case "val_buffer": Callback.addr(val_buffer);
			case "buffer_append": Callback.addr(buffer_append);
			case "buffer_append_sub": Callback.addr(buffer_append_sub);
			case "buffer_append_char": Callback.addr(buffer_append_char);
			case "buffer_to_string": Callback.addr(buffer_to_string);
			case "val_is_buffer": Callback.addr(val_is_buffer);
			case "val_to_buffer": Callback.addr(val_to_buffer);
			case "buffer_size": Callback.addr(buffer_size);
			case "buffer_data": Callback.addr(buffer_data);
			case "buffer_val": Callback.addr(buffer_val);
			case "buffer_set_size": Callback.addr(buffer_set_size);
			case "val_call0": Callback.addr(val_call0);
			case "val_call1": Callback.addr(val_call1);
			case "val_call2": Callback.addr(val_call2);
			case "val_call3": Callback.addr(val_call3);
			case "val_callN": Callback.addr(val_callN);
			case "val_call0_traceexcept": Callback.addr(val_call0_traceexcept);
			case "val_ocall0": Callback.addr(val_ocall0);
			case "val_ocall1": Callback.addr(val_ocall1);
			case "val_ocall2": Callback.addr(val_ocall2);
			case "val_ocallN": Callback.addr(val_ocallN);
			case "val_id": Callback.addr(val_id);
			case "alloc_field": Callback.addr(alloc_field);
			case "alloc_field_numeric": Callback.addr(alloc_field_numeric);
			case "val_field": Callback.addr(val_field);
			case "val_field_numeric": Callback.addr(val_field_numeric);
			case "val_field_name": Callback.addr(val_field_name);
			case "val_iter_fields" | "val_iter_field_vals": Callback.addr(val_iter_fields);
			case "alloc_kind": Callback.addr(alloc_kind);
			case "kind_share": Callback.addr(kind_share);
			case "hx_alloc": Callback.addr(hx_alloc);
			case "val_gc": Callback.addr(val_gc);
			case "val_gc_ptr": Callback.addr(val_gc_ptr);
			case "alloc_root": Callback.addr(alloc_root);
			case "free_root": Callback.addr(free_root);
			case "val_gc_add_root": Callback.addr(val_gc_add_root);
			case "val_gc_remove_root": Callback.addr(val_gc_remove_root);
			case "create_root": Callback.addr(create_root);
			case "query_root": Callback.addr(query_root);
			case "destroy_root": Callback.addr(destroy_root);
			// (the collector's: nothing to do on Neko, nor here)
			case "gc_enter_blocking" | "gc_exit_blocking" | "gc_safe_point" | "gc_add_root" | "gc_remove_root" | "gc_set_top_of_stack"
				| "gc_change_managed_memory" | "hx_register_prim" | "gc_try_blocking" | "gc_try_unblocking":
				Callback.addr(none);
			case _: Ptr.nil();
		}
	}

	public static inline function resolver():Ptr
		return Callback.addr(resolve);

	@:hxmc.callback static function none():Ptr
		return Ptr.nil();

	// ---- errors

	@:hxmc.callback static function val_throw(v:Ptr):Void
		throw new NekoError(value(v));

	@:hxmc.callback static function hx_error():Void
		throw VM.failure("An unknown error has occurred.", "", 1);

	@:hxmc.callback static function hx_fail(msg:Ptr, file:Ptr, line:Int):Void
		throw VM.failure(cstring(msg).toString(), cstring(file).toString(), line);

	// ---- types and scalars

	@:hxmc.callback static function val_type(p:Ptr):Int {
		var v = value(p);
		if (v == null) return 0;
		if (Tag.isInt(v)) return 0xFF;
		if (Tag.isFloat(v)) return 1;
		if (Tag.isBool(v)) return 2;
		if (Tag.isString(v)) return 3;
		if (Tag.isObject(v)) {
			// (a Haxe Array or String is one)
			var o = v.asObj();
			if (Tag.isArray(o.get(idA))) return 5;
			if (Tag.isString(o.get(idS))) return 3;
			return 4;
		}
		if (Tag.isArray(v)) return 5;
		if (Tag.isFunction(v)) return 6;
		if (Tag.isAbstract(v)) return 0x100;
		return 0;
	}

	@:hxmc.callback static function val_kind(p:Ptr):Ptr {
		var a = abs(value(p));
		return a == null ? Ptr.nil() : a.kind;
	}

	@:hxmc.callback static function val_to_kind(p:Ptr, kind:Ptr):Ptr {
		var a = abs(value(p));
		return a == null || a.kind != kind ? Ptr.nil() : a.data;
	}

	@:hxmc.callback static function val_data(p:Ptr):Ptr {
		var a = abs(value(p));
		return a == null ? Ptr.nil() : a.data;
	}

	@:hxmc.callback static function val_fun_nargs(p:Ptr):Int {
		var v = value(p);
		return Tag.isFunction(v) ? v.asFun().nargs : -2;
	}

	@:hxmc.callback static function val_bool(p:Ptr):Int
		return value(p) == true ? 1 : 0;

	@:hxmc.callback static function val_int(p:Ptr):Int {
		var v = value(p);
		return Tag.isInt(v) ? v.asInt() : Tag.isFloat(v) ? Std.int(v.asFloat()) : 0;
	}

	@:hxmc.callback static function val_float(p:Ptr):Float
		return number(value(p));

	@:hxmc.callback static function val_number(p:Ptr):Float
		return number(value(p));

	@:hxmc.callback static function alloc_null():Ptr
		return handle(null);

	// (C's bool: the low byte)
	@:hxmc.callback static function alloc_bool(b:Int):Ptr
		return handle(b & 0xFF != 0);

	// (Neko's int: 31 bits)
	@:hxmc.callback static function alloc_int(i:Int):Ptr
		return handle((i << 1) >> 1);

	@:hxmc.callback static function alloc_best_int(i:Int):Ptr
		return handle(i);

	@:hxmc.callback static function alloc_int32(i:Int):Ptr
		return handle(i);

	@:hxmc.callback static function alloc_float(f:Float):Ptr
		return handle(f);

	@:hxmc.callback static function alloc_empty_object():Ptr
		return handle(new NObj());

	@:hxmc.callback static function alloc_abstract(kind:Ptr, data:Ptr):Ptr
		return handle(new NAbs("cffi", new CAbs(kind, data)));

	@:hxmc.callback static function create_abstract(kind:Ptr, size:Int, finalizer:Ptr):Ptr {
		var v:NValue = new NAbs("cffi", new CAbs(kind, zeroed(size)));
		var h = handle(v);
		setFinalizer(v, finalizer);
		return h;
	}

	@:hxmc.callback static function free_abstract(p:Ptr):Void {
		var a = abs(value(p));
		if (a != null) {
			a.kind = Ptr.nil();
			a.finalizer = Ptr.nil();
		}
	}

	// ---- strings

	@:hxmc.callback static function val_strlen(p:Ptr):Int {
		var v = value(p);
		if (Tag.isString(v)) return v.asStr().length();
		if (Tag.isObject(v)) {
			var l = v.asObj().get(idLength);
			if (Tag.isInt(l)) return l.asInt();
		}
		return 0;
	}

	@:hxmc.callback static function alloc_string(s:Ptr):Ptr
		return handle(str(cstring(s)));

	@:hxmc.callback static function alloc_string_len(s:Ptr, n:Int):Ptr
		return handle(str(s.isNull() ? Bytes.alloc(n) : copied(s, n)));

	@:hxmc.callback static function alloc_raw_string(n:Int):Ptr
		return handle(new NStr(Bytes.alloc(n)));

	@:hxmc.callback static function val_string(p:Ptr):Ptr {
		var s = nstr(value(p));
		return s == null ? Ptr.nil() : pin(s);
	}

	@:hxmc.callback static function val_dup_string(p:Ptr):Ptr {
		var s = nstr(value(p));
		var n = s == null ? 0 : s.b.length;
		var r = zeroed(n + 1);
		if (n > 0) LibC.memcpy(r, BytesPtr.of(s.b, 0, n), (n : I64));
		return r;
	}

	@:hxmc.callback static function alloc_string_data(s:Ptr, n:Int):Ptr {
		var r = zeroed(n + 1);
		if (n > 0) LibC.memcpy(r, s, (n : I64));
		return r;
	}

	// wchar_t: 4 bytes on Linux and macOS, 2 on Windows
	static inline function wcharSize():Int
		return Platform.os() == 2 ? 2 : 4;

	@:hxmc.callback static function alloc_wstring_len(w:Ptr, n:Int):Ptr {
		var b = new haxe.io.BytesBuffer(), size = wcharSize();
		for (i in 0...n) {
			var c = size == 2 ? Mem.getU16(w, i * 2) : Mem.getI32(w, i * 4);
			if (c <= 0x7F) b.addByte(c);
			else if (c <= 0x7FF) {
				b.addByte(0xC0 | (c >> 6));
				b.addByte(0x80 | (c & 63));
			} else if (c <= 0xFFFF) {
				b.addByte(0xE0 | (c >> 12));
				b.addByte(0x80 | ((c >> 6) & 63));
				b.addByte(0x80 | (c & 63));
			} else {
				b.addByte(0xF0 | (c >> 18));
				b.addByte(0x80 | ((c >> 12) & 63));
				b.addByte(0x80 | ((c >> 6) & 63));
				b.addByte(0x80 | (c & 63));
			}
		}
		return handle(str(b.getBytes()));
	}

	// the UTF-8 of a string as wchar_t, up to its first NUL, in memory freed
	// when the call returns (dup: kept)
	static function wstring(p:Ptr, keep:Bool):Ptr {
		var s = nstr(value(p));
		var b = s == null ? Bytes.alloc(0) : s.b;
		var size = wcharSize(), out = [], i = 0;
		while (i < b.length) {
			var c = b.get(i++);
			if (c == 0) break;
			inline function next()
				return i < b.length ? b.get(i++) & 0x3F : 0;
			if (c < 0x80) out.push(c);
			else if (c < 0xE0) out.push(((c & 0x1F) << 6) | next());
			else if (c < 0xF0) {
				var c2 = next();
				out.push(((c & 0x0F) << 12) | (c2 << 6) | next());
			} else {
				var c2 = next(), c3 = next();
				out.push(((c & 0x07) << 18) | (c2 << 12) | (c3 << 6) | next());
			}
		}
		var r = keep ? zeroed((out.length + 1) * size) : temp(ctx(), (out.length + 1) * size);
		for (k in 0...out.length)
			if (size == 2) Mem.setI16(r, k * 2, out[k]) else Mem.setI32(r, k * 4, out[k]);
		return r;
	}

	@:hxmc.callback static function val_wstring(p:Ptr):Ptr
		return wstring(p, false);

	@:hxmc.callback static function val_dup_wstring(p:Ptr):Ptr
		return wstring(p, true);

	// ---- arrays

	@:hxmc.callback static function alloc_array(n:Int):Ptr
		return handle(newArray == null ? (Arr.make(n) : NValue) : VM.current().callN(newArray, [n]));

	@:hxmc.callback static function val_array_size(p:Ptr):Int {
		var v = value(p);
		if (Tag.isArray(v)) return v.asArr().length;
		var l = Tag.isObject(v) ? v.asObj().get(idLength) : null;
		return Tag.isInt(l) ? l.asInt() : 0;
	}

	@:hxmc.callback static function val_array_set_size(p:Ptr, n:Int):Void
		throw notImplemented("api_val_array_set_size");

	@:hxmc.callback static function val_array_i(p:Ptr, i:Int):Ptr {
		var a = narr(value(p));
		return handle(a == null || i < 0 || i >= a.length ? null : a[i]);
	}

	@:hxmc.callback static function val_array_set_i(p:Ptr, i:Int, v:Ptr):Void {
		var a = narr(value(p));
		if (a != null && i >= 0 && i < a.length) a[i] = value(v);
	}

	@:hxmc.callback static function val_array_push(p:Ptr, v:Ptr):Void {
		var a = value(p);
		VM.current().callEx(a, obj(a).get(idPush), [value(v)]);
	}

	// the array's elements as handles in native memory, written back when the
	// call returns
	@:hxmc.callback static function val_array_value(p:Ptr):Ptr {
		var a = narr(value(p));
		if (a == null) return Ptr.nil();
		var c = ctx();
		for (pin in c.pins)
			if (pin.arr == a) return pin.mem;
		var m = zeroed(a.length * 8);
		for (i in 0...a.length)
			Mem.setPtr(m, i * 8, handle(a[i]));
		var pin = new Pin(m);
		pin.arr = a;
		c.pins.push(pin);
		return m;
	}

	// ---- buffers: Neko's (alloc_buffer ... buffer_to_string), and strings
	// as byte buffers (val_to_buffer, alloc_buffer_len ...), as the bridge has
	// them

	static function nbuf(p:Ptr):Null<NBuf> {
		var v = value(p);
		return Tag.isAbstract(v) && v.asAbs().kind == "buffer" ? v.asAbs().data : null;
	}

	static function bufOf(p:Ptr):NBuf {
		var b = nbuf(p);
		if (b == null) throw VM.error("ndll: not a buffer");
		return b;
	}

	@:hxmc.callback static function alloc_buffer(s:Ptr):Ptr {
		var b = new NBuf();
		if (!s.isNull()) b.add(cstring(s));
		return handle(new NAbs("buffer", b));
	}

	@:hxmc.callback static function buffer_append(p:Ptr, s:Ptr):Void
		bufOf(p).add(cstring(s));

	@:hxmc.callback static function buffer_append_sub(p:Ptr, s:Ptr, n:Int):Void
		bufOf(p).add(copied(s, n));

	@:hxmc.callback static function buffer_append_char(p:Ptr, c:Int):Void
		throw notImplemented("api_buffer_append_char");

	@:hxmc.callback static function val_buffer(p:Ptr, v:Ptr):Void
		bufOf(p).add(VM.current().toBytes(value(v)));

	@:hxmc.callback static function buffer_to_string(p:Ptr):Ptr {
		var b = bufOf(p);
		return handle(str(b.b.sub(0, b.len)));
	}

	@:hxmc.callback static function alloc_buffer_len(n:Int):Ptr
		return handle(str(Bytes.alloc(n + 1)));

	@:hxmc.callback static function val_is_buffer(p:Ptr):Int
		return Tag.isString(value(p)) ? 1 : 0;

	@:hxmc.callback static function val_to_buffer(p:Ptr):Ptr {
		var s = nstr(value(p));
		return s == null ? Ptr.nil() : handle(s);
	}

	@:hxmc.callback static function buffer_size(p:Ptr):Int {
		var b = nbuf(p);
		return b != null ? b.len : val_strlen(p);
	}

	@:hxmc.callback static function buffer_data(p:Ptr):Ptr
		return val_string(p);

	@:hxmc.callback static function buffer_val(p:Ptr):Ptr
		return handle(nstr(value(p)));

	@:hxmc.callback static function buffer_set_size(p:Ptr, n:Int):Void
		throw notImplemented("api_buffer_set_size");

	// ---- calls

	static function callp(f:Ptr, args:Array<NValue>):Ptr
		return handle(VM.current().callEx(null, value(f), args));

	static function ocall(o:Ptr, id:Int, args:Array<NValue>):Ptr {
		var v = value(o);
		return handle(VM.current().callEx(v, obj(v).get(id), args));
	}

	static function argsAt(p:Ptr, n:Int):Array<NValue>
		return [for (i in 0...n) value(Mem.getPtr(p, i * 8))];

	@:hxmc.callback static function val_call0(f:Ptr):Ptr
		return callp(f, []);

	@:hxmc.callback static function val_call1(f:Ptr, a:Ptr):Ptr
		return callp(f, [value(a)]);

	@:hxmc.callback static function val_call2(f:Ptr, a:Ptr, b:Ptr):Ptr
		return callp(f, [value(a), value(b)]);

	@:hxmc.callback static function val_call3(f:Ptr, a:Ptr, b:Ptr, c:Ptr):Ptr
		return callp(f, [value(a), value(b), value(c)]);

	@:hxmc.callback static function val_callN(f:Ptr, args:Ptr, n:Int):Ptr
		return callp(f, argsAt(args, n));

	@:hxmc.callback static function val_call0_traceexcept(f:Ptr):Ptr
		throw notImplemented("api_val_call0_traceexcept");

	@:hxmc.callback static function val_ocall0(o:Ptr, id:Int):Ptr
		return ocall(o, id, []);

	@:hxmc.callback static function val_ocall1(o:Ptr, id:Int, a:Ptr):Ptr
		return ocall(o, id, [value(a)]);

	@:hxmc.callback static function val_ocall2(o:Ptr, id:Int, a:Ptr, b:Ptr):Ptr
		return ocall(o, id, [value(a), value(b)]);

	@:hxmc.callback static function val_ocallN(o:Ptr, id:Int, args:Ptr, n:Int):Ptr
		return ocall(o, id, argsAt(args, n));

	// ---- fields

	@:hxmc.callback static function val_id(name:Ptr):Int
		return Fields.idBytes(cstring(name));

	@:hxmc.callback static function alloc_field(o:Ptr, id:Int, v:Ptr):Void
		obj(value(o)).set(id, value(v));

	@:hxmc.callback static function alloc_field_numeric(o:Ptr, id:Int, f:Float):Void
		obj(value(o)).set(id, f);

	@:hxmc.callback static function val_field(o:Ptr, id:Int):Ptr {
		var v = value(o);
		return handle(Tag.isObject(v) ? v.asObj().get(id) : null);
	}

	@:hxmc.callback static function val_field_numeric(o:Ptr, id:Int):Float {
		var v = value(o);
		var f = Tag.isObject(v) ? v.asObj().get(id) : null;
		return f == true ? 1.0 : number(f);
	}

	@:hxmc.callback static function val_field_name(id:Int):Ptr {
		var b = Fields.nameBytes(id);
		return handle(b == null ? null : new NStr(b));
	}

	// f(value, field, cookie) for each field of the object (its own)
	@:hxmc.callback static function val_iter_fields(o:Ptr, f:Ptr, cookie:Ptr):Void {
		var v = value(o);
		if (!Tag.isObject(v)) return;
		var ob = v.asObj();
		var ids = [for (i in 0...ob.n) ob.ids[i]], vals = [for (i in 0...ob.n) ob.vals[i]];
		for (i in 0...ids.length)
			Call.iterField(f, handle(vals[i]), ids[i], cookie);
	}

	// ---- kinds

	@:hxmc.callback static function alloc_kind():Ptr {
		lock.acquire();
		var k = nextKind;
		nextKind += 4;
		lock.release();
		return Ptr.ofI64((k : I64));
	}

	// the kind shared under `name`: *k's if it is the first
	@:hxmc.callback static function kind_share(k:Ptr, name:Ptr):Void {
		var n = cstring(name).toString();
		lock.acquire();
		var shared = kinds.get(n);
		if (shared == null) kinds.set(n, Mem.getI64(k, 0)) else Mem.setI64(k, 0, shared);
		lock.release();
	}

	// ---- memory and roots

	@:hxmc.callback static function hx_alloc(size:Int):Ptr
		return zeroed(size);

	// an abstract's finalizer (null: none), which replaces the one it had;
	// other values' are not run (the bridge makes them abstracts for Neko's
	// collector)
	@:hxmc.callback static function val_gc(v:Ptr, f:Ptr):Void
		setFinalizer(value(v), f);

	// (memory of hx_alloc's: never freed, so no finalizer to run)
	@:hxmc.callback static function val_gc_ptr(p:Ptr, f:Ptr):Void {}

	static function setFinalizer(v:NValue, f:Ptr) {
		var a = abs(v);
		if (a == null) return;
		a.finalizer = f;
		if (!f.isNull() && !a.finalising) {
			a.finalising = true;
			NativeGc.finalise(finalize, v.raw());
		}
	}

	// the collector found an abstract unreachable: its finalizer is called
	// with its handle (the slot holding it again for that), then the slot is
	// given back
	static function finalize(o:Dynamic):Void {
		var v:NValue = o, a = abs(v);
		a.finalising = false;
		var f = a.finalizer;
		if (!f.isNull()) {
			if (a.slot != 0) @:privateAccess hxmc.rt.Gc.weakSet(a.slot, o);
			var c = ctx();
			var vals = c.vals.length, pins = c.pins.length;
			try {
				Call.finalizer(f, handle(v));
			} catch (e:Dynamic) {
				close(c, vals, pins);
				throw e;
			}
			close(c, vals, pins);
		}
		if (a.slot != 0) {
			@:privateAccess hxmc.rt.Gc.weakFree(a.slot);
			a.slot = 0;
		}
	}

	@:hxmc.callback static function alloc_root():Ptr {
		var cell = zeroed(8);
		Mem.setPtr(cell, 0, word(HNULL, LASTING, 0));
		addCell(cell);
		return cell;
	}

	@:hxmc.callback static function free_root(cell:Ptr):Void {
		if (removeCell(cell)) LibC.free(cell);
	}

	@:hxmc.callback static function val_gc_add_root(cell:Ptr):Void
		addCell(cell);

	@:hxmc.callback static function val_gc_remove_root(cell:Ptr):Void
		removeCell(cell);

	static function addCell(cell:Ptr) {
		lock.acquire();
		cells.push(cell.toI64());
		lock.release();
	}

	static function removeCell(cell:Ptr):Bool {
		lock.acquire();
		var i = cells.indexOf(cell.toI64());
		if (i >= 0) cells.splice(i, 1);
		lock.release();
		return i >= 0;
	}

	// a gcroot: a lasting handle, which query_root answers as the value
	@:hxmc.callback static function create_root(v:Ptr):Ptr {
		var x = value(v);
		lock.acquire();
		var i = addLasting(x);
		rootHandles.push(i);
		lock.release();
		return word(i, LASTING, 0);
	}

	@:hxmc.callback static function query_root(r:Ptr):Ptr
		return r;

	@:hxmc.callback static function destroy_root(r:Ptr):Void {
		lock.acquire();
		rootHandles.remove((r.toI64() >> 12).toInt());
		lock.release();
	}
}

// one thread's handles and the native memory its calls were given
@:hxmc.unsafe(gc)
class Ctx {
	public final id:Int;
	public final vals:Array<NValue> = [];
	public final pins:Array<Pin> = [];

	public function new(id:Int)
		this.id = id;
}

// native memory of a call: an array's handles (written back when the call
// returns), or a temporary
@:hxmc.unsafe(gc)
class Pin {
	public var mem:Ptr;
	public var arr:Null<NArr> = null;

	public function new(mem:Ptr)
		this.mem = mem;
}

// an abstract of a library: its kind and data, C's; the weak slot its
// handle is (0: none yet), its finalizer
@:hxmc.unsafe(gc)
class CAbs {
	public var kind:Ptr;
	public var data:Ptr;
	public var slot = 0;
	public var finalizer:Ptr = Ptr.nil();
	// (a finaliser of the collector registered)
	public var finalising = false;

	public function new(kind:Ptr, data:Ptr) {
		this.kind = kind;
		this.data = data;
	}
}

// calls of a library's C functions (not @:hxmc.fast: they call back)
@:hxmc.c extern class Call {
	@:hxmc.indirect static function call0(f:Ptr):Ptr;
	@:hxmc.indirect static function call1(f:Ptr, a:Ptr):Ptr;
	@:hxmc.indirect static function call2(f:Ptr, a:Ptr, b:Ptr):Ptr;
	@:hxmc.indirect static function call3(f:Ptr, a:Ptr, b:Ptr, c:Ptr):Ptr;
	@:hxmc.indirect static function call4(f:Ptr, a:Ptr, b:Ptr, c:Ptr, d:Ptr):Ptr;
	@:hxmc.indirect static function call5(f:Ptr, a:Ptr, b:Ptr, c:Ptr, d:Ptr, e:Ptr):Ptr;
	@:hxmc.indirect static function callMult(f:Ptr, args:Ptr, n:Int):Ptr;
	@:hxmc.indirect static function setLoader(f:Ptr, resolve:Ptr):Void;
	@:hxmc.indirect static function iterField(f:Ptr, v:Ptr, id:Int, cookie:Ptr):Void;
	@:hxmc.indirect static function finalizer(f:Ptr, v:Ptr):Void;
	@:hxmc.indirect static function fflush(f:Ptr, stream:Ptr):Int;
}
