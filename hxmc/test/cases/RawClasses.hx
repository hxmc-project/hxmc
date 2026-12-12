import hxmc.I64;
import hxmc.unsafe.LibC;
import hxmc.unsafe.Mem;
import hxmc.unsafe.Ptr;

// Classed raw memory (hxmc.unsafe.Mem's field*, elem*, const*: Opt.MFieldAt,
// MElem, MConst) and the folds a JIT's code meets: a store of one class
// leaves loads of the others where they were, and a call's summary says
// which; a byte's bounds decide its comparisons (Opt.range), x + 1 after x <
// y does not wrap (Opt.impliedNoWrap) but does without the fact, an Int
// extended and masked is zero-extended, a @:hxmc.bss block's address plus a
// constant is an address (Opt.symAddrs), an index of a loop's counter
// (x64 Isel.zextIndex).
@:hxmc.unsafe(gc) class RawClasses {
	@:hxmc.bss(64) static var B:Ptr;

	static function main() {
		var o = LibC.malloc(64), arr = LibC.malloc(8 * 16), tab = LibC.malloc(16);
		Mem.setI32(tab, 0, 7);
		Mem.setI32(tab, 4, 9);
		// fields of other offsets, an element store, a call between
		Mem.setFieldI64(o, 0, 100);
		Mem.setFieldI64(o, 8, 1);
		var a = Mem.fieldI64(o, 0);
		Mem.setFieldI64(o, 8, 2);
		Mem.setElemI64At(arr, 0, 3, 5);
		var b = Mem.fieldI64(o, 0);
		bump(o);
		var c = Mem.fieldI64(o, 8);
		Sys.println('fields ${a} ${b} ${c} ${Mem.elemI64At(arr, 0, 3)}');
		// a field written through plain raw memory, then read as a field
		Mem.setI64(o, 16, 41);
		var d = Mem.fieldI64(o, 16);
		Mem.setI64(o.add(16), 0, d + 1);
		Sys.println('mixed ${d} ${Mem.fieldI64(o, 16)}');
		// a field at an offset that is not a literal: any memory
		var k = 24;
		Mem.setFieldI64(o, k, 3);
		Mem.setI64(o, 24, 4);
		Sys.println('dynamic ${Mem.fieldI64(o, k)} ${Mem.constI32(tab, 0) + Mem.constI32(tab, 4)}');
		// elements in a loop, read back through a counter's index
		for (i in 0...16)
			Mem.setElemI64At(arr, 0, i, i * i);
		var s:I64 = 0;
		for (i in 0...16)
			s += Mem.elemI64At(arr, 0, i) + Mem.getI64At(arr, 0, i);
		Sys.println('elems ${s}');
		// a byte's bounds
		var bytes = LibC.malloc(4);
		Mem.setI8(bytes, 0, 0xff);
		Mem.setI8(bytes, 1, 0x80);
		var u = Mem.getU8(bytes, 0), v = Mem.getI8(bytes, 1);
		var n = 0;
		if (u <= 0xd7ff) n++;
		if (u > 255) n += 10;
		if (u >= 255) n += 100;
		if (v < -128) n += 1000;
		if (v == -128) n += 10000;
		var w = pick(bytes, 4) + pick(bytes, 0);
		Sys.println('bytes ${n} ${w}');
		// x + 1 below a bound, and at the largest Int
		Sys.println('wrap ${step(2147483646, 2147483647)} ${step(2147483647, 0)} ${stepBelow(2147483646)} ${stepBelow(2147483647)}');
		// an Int extended and masked
		Sys.println('mask ${hex(masked(-1))} ${masked(5)}');
		// a static block's fields at constant offsets
		Mem.setI32(B.add(8), 0, 5);
		Mem.setI32(B.add(4), 8, 6);
		Sys.println('bss ${Mem.getI32(B.add(4).add(4), 0)} ${Mem.getI32(B, 12)} ${B.add(12) == B.add(8).add(4)}');
		// wide constants in a loop
		var t:I64 = 0;
		for (i in 0...4)
			t = t ^ (((0xfffe : I64) << 48) | i);
		Sys.println('wide ${hex(t)}');
	}

	// (writes field 8: its summary leaves field 0 as it was)
	static function bump(o:Ptr) {
		Mem.setFieldI64(o, 8, Mem.fieldI64(o, 8) + 40);
	}

	static function pick(p:Ptr, i:Int):Int {
		var c = i < 4 ? Mem.getU8(p, i) : -1;
		return c <= 0xffff ? c + 1 : c + 2;
	}

	static function step(x:Int, y:Int):String {
		if (x < y) {
			var z = x + 1;
			return z < x ? "wrapped" : "" + z;
		}
		var z = x + 1;
		return z < x ? "wrapped" : "" + z;
	}

	static function stepBelow(x:Int):String {
		if (x <= 2147483646) {
			var z = x + 1;
			return z < x ? "wrapped" : "" + z;
		}
		var z = x + 1;
		return z < x ? "wrapped" : "" + z;
	}

	static function hex(v:I64):String
		return StringTools.hex((v >>> 32).toInt(), 8) + StringTools.hex(v.toInt(), 8);

	static function masked(x:Int):I64
		return (x : I64) & (((1 : I64) << 32) - 1);
}
