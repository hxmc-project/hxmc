// hxmc.Value (docs/plans/value.md): a tagged word in locals, arguments,
// results, captures, class fields, enum arguments and the elements of a
// Vector<Value> (a NativeArray of words): the bits of each kind, the tests
// (the tag alone), the conversions (a box from Dynamic encoded by ofDynamic,
// a number boxed by toDynamic), a type parameter's ==, and words that live
// long next to references while minor and major collections move what they
// refer to (the collector skips the numbers: RT_VERIFY checks every slot).
// No allocation for numbers stored: GcStats' bytes over a loop of stores.
import hxmc.Value;

class Box {
	public var v:Value;
	public var tag:Int;

	public function new(v:Value, tag:Int) {
		this.v = v;
		this.tag = tag;
	}
}

enum Tree {
	Leaf(v:Value);
	Node(l:Tree, r:Tree);
}

class Pair<T> {
	public var a:T;
	public var b:T;

	public function new(a:T, b:T) {
		this.a = a;
		this.b = b;
	}
}

class ValueWords {
	static var bad = 0;

	static function check(what:String, ok:Bool)
		if (!ok) {
			bad++;
			Sys.println("FAIL " + what);
		}

	static function show(v:Value):String
		return if (v.isNull()) "null" else if (v.isInt()) "i:" + v.intValue() else if (v.isFloat()) "f:" + v.floatValue() else "r:" + Std.string(v.toDynamic());

	static function hex(v:Value):String
		return StringTools.hex((v.bits() >>> 32).toInt(), 8) + "_" + StringTools.hex(v.bits().toInt(), 8);

	// (not inlined: words through an argument and a result)
	@:noInline static function add(a:Value, b:Value):Value
		return a.isInt() && b.isInt() ? Value.ofInt(a.intValue() + b.intValue()) : Value.ofFloat(a.toFloat() + b.toFloat());

	// (Value.ofBits is unsafe: a reference's bits must be a live object's)
	@:hxmc.unsafe static function viaBits(v:Value):Value
		return Value.ofBits(v.bits());

	// a function typed with Value called by generic code with a box (an Array<T>'s element, a T from Dynamic)
	@:noInline static function first<T>(a:Array<T>, f:T->Bool):Bool
		return f(a[0]);

	@:noInline static function callDyn<T>(f:Dynamic, x:T):Bool {
		var g:T->Bool = f;
		return g(x);
	}

	@:noInline static function id<T>(x:T):T
		return x;

	static function sum(t:Tree):Float
		return switch t {
			case Leaf(v): v.isNumber() ? v.toFloat() : 0;
			case Node(l, r): sum(l) + sum(r);
		}

	static function main() {
		// the words
		Sys.println([for (v in [Value.ofInt(0), Value.ofInt(-1), Value.ofInt(0x7FFFFFFF), Value.ofFloat(0), Value.ofFloat(-0.0), Value.ofFloat(1.5),
			Value.ofFloat(Math.NaN), Value.ofFloat(Math.NEGATIVE_INFINITY), Value.ofFloat(5e-324)]) hex(v)].join(" "));
		var nul:Value = null;
		check("null is 0", nul.bits() == (0 : hxmc.I64) && nul.isNull() && nul.isRef() && !nul.isNumber());
		// the tests
		var kinds = [Value.ofInt(7), Value.ofFloat(7), Value.ofRef("s"), Value.ofBool(true), nul];
		Sys.println([for (v in kinds) (v.isInt() ? "I" : "") + (v.isFloat() ? "F" : "") + (v.isNumber() ? "N" : "") + (v.isRef() ? "R" : "") + (v.isNull() ? "0" : "")].join(" "));
		// the conversions
		check("toInt of a Float", Value.ofFloat(-3.75).toInt() == -3);
		check("toFloat of an Int", Value.ofInt(-3).toFloat() == -3.0);
		check("toBool", Value.ofBool(true).toBool() && !Value.ofBool(false).toBool());
		check("ofDynamic of an Int's box", Value.ofDynamic((12345 : Dynamic)).isInt() && Value.ofDynamic((12345 : Dynamic)).intValue() == 12345);
		check("ofDynamic of a Float's box", Value.ofDynamic((2.5 : Dynamic)).isFloat() && Value.ofDynamic((2.5 : Dynamic)).floatValue() == 2.5);
		check("ofDynamic of a whole Float's box", Value.ofDynamic((2.0 : Dynamic)).isFloat());
		check("ofDynamic of a String", Value.ofDynamic(("x" : Dynamic)).isRef());
		check("ofRef of a box", Value.ofRef((2.5 : Dynamic)).isFloat() && Value.ofRef((2.5 : Dynamic)).floatValue() == 2.5);
		// a number reaching a Value from storage that holds Dynamic is a word
		// again (a box decoded): a cast, an Array<Value>, a Map, a type parameter
		var dyn:Dynamic = 2.5;
		var cv:Value = cast dyn;
		check("a cast from Dynamic", cv.isFloat() && cv.floatValue() == 2.5);
		var arr:Array<Value> = [Value.ofInt(1), Value.ofFloat(2.5), Value.ofRef("a")];
		arr.push(Value.ofInt(100000));
		check("an Array<Value>", arr[0].isInt() && arr[1].isFloat() && arr[2].isRef() && arr.pop().isInt() && arr.length == 3);
		var m = new Map<String, Value>();
		m.set("f", Value.ofFloat(1.5));
		m.set("i", Value.ofInt(-7));
		check("a Map<String, Value>", m.get("f").isFloat() && m.get("i").isInt() && m.get("i").intValue() == -7 && m.get("none").isNull());
		var tv:Value = cast id((7 : Dynamic));
		check("a type parameter's box", tv.isInt() && tv.intValue() == 7);
		check("a Value function called by generic code", first([Value.ofInt(7)], v -> v.isInt()) && first([Value.ofFloat(0.5)], v -> v.isFloat())
			&& callDyn((v:Value) -> v.isInt() && v.intValue() == 3, (3 : Dynamic)) && callDyn((v:Value) -> v.isFloat(), (2.5 : Dynamic)));
		check("toDynamic", Std.string(Value.ofInt(3).toDynamic()) == "3" && Std.string(Value.ofFloat(0.5).toDynamic()) == "0.5"
			&& Std.isOfType(Value.ofFloat(0.5).toDynamic(), Float));
		check("Std.isOfType of a Value", Std.isOfType(Value.ofInt(3), Int) && Std.isOfType(Value.ofFloat(3.5), Float) && Std.isOfType(Value.ofRef("s"), String));
		check("Std.string of a Value", Std.string(Value.ofInt(-8)) == "-8" && Std.string(Value.ofFloat(1.25)) == "1.25");
		// == is a type parameter's; same compares the words
		check("== across kinds", Value.ofInt(3) == Value.ofFloat(3.0) && Value.ofFloat(Math.NaN) != Value.ofFloat(Math.NaN));
		check("same", !Value.same(Value.ofInt(3), Value.ofFloat(3.0)) && Value.same(Value.ofFloat(Math.NaN), Value.ofFloat(Math.NaN)));
		check("ofBits", viaBits(Value.ofFloat(1.5)).floatValue() == 1.5 && viaBits(Value.ofRef("r")).toDynamic() == "r");
		// arguments, results, captures, a type parameter's value
		check("add Ints", show(add(Value.ofInt(40), Value.ofInt(2))) == "i:42");
		check("add mixed", show(add(Value.ofInt(40), Value.ofFloat(2.5))) == "f:42.5");
		var k = Value.ofFloat(0.25);
		var f = (x:Value) -> add(x, k);
		check("a capture", show(f(Value.ofInt(1))) == "f:1.25");
		check("through T", show(id(Value.ofInt(9))) == "i:9" && show(id(Value.ofRef("t"))) == "r:t");
		var p = new Pair<Value>(Value.ofInt(1), Value.ofFloat(2));
		check("a generic class's fields", show(p.a) == "i:1" && show(p.b) == "f:2");
		check("an enum's arguments", sum(Node(Leaf(Value.ofInt(2)), Node(Leaf(Value.ofFloat(0.5)), Leaf(Value.ofRef("x"))))) == 2.5);
		// a Vector<Value>: words and references side by side
		var vec = new haxe.ds.Vector<Value>(6);
		check("a new vector holds null", vec[0].isNull());
		vec[0] = Value.ofInt(1);
		vec[1] = Value.ofFloat(2.5);
		vec[2] = Value.ofRef(new Box(Value.ofInt(3), 3));
		vec[3] = Value.ofRef("str");
		vec[4] = nul;
		vec[5] = Value.ofBool(false);
		Sys.println([for (i in 0...vec.length) show(vec[i])].join(" "));
		var copy = new haxe.ds.Vector<Value>(6);
		haxe.ds.Vector.blit(vec, 0, copy, 0, 6);
		check("blit", show(copy[1]) == "f:2.5" && show(copy[3]) == "r:str");
		var lit = hxmc.NativeArray.literal([Value.ofInt(4), Value.ofFloat(4.5)]);
		check("a literal", show(lit[0]) == "i:4" && show(lit[1]) == "f:4.5");
		// no allocation for numbers stored into fields and vectors
		var box = new Box(Value.ofInt(0), 0);
		var b0 = hxmc.GcStats.bytesAllocated();
		for (i in 0...100000) {
			box.v = Value.ofFloat(box.v.toFloat() + 0.5);
			vec[i % 2] = (i & 1) == 0 ? Value.ofInt(i) : Value.ofFloat(i * 0.5);
		}
		var allocated = hxmc.GcStats.bytesAllocated() - b0;
		check("numbers stored allocate nothing (" + allocated + " bytes)", allocated == 0);
		Sys.println(show(box.v) + " " + show(vec[0]) + " " + show(vec[1]));
		// words that live long next to references: old storage rewritten while
		// garbage collects, a major collection moving the referenced objects
		var n = 4096;
		var store = new haxe.ds.Vector<Value>(n);
		var boxes = new haxe.ds.Vector<Box>(n);
		for (i in 0...n) {
			store[i] = i % 3 == 0 ? Value.ofRef(new Box(Value.ofFloat(i + 0.5), i)) : i % 3 == 1 ? Value.ofInt(i) : Value.ofFloat(i * 0.25);
			boxes[i] = new Box(i % 2 == 0 ? Value.ofInt(-i) : Value.ofRef("b" + i), i);
		}
		hxmc.NativeGc.collect(true);
		var garbage:Box = null;
		for (round in 0...40) {
			for (i in 0...n) {
				var v = store[i];
				if (v.isInt()) store[i] = Value.ofInt(v.intValue() + 1)
				else if (v.isFloat()) store[i] = Value.ofFloat(v.floatValue() + 1)
				else if ((i + round) % 7 == 0) {
					var b:Box = cast v.toDynamic();
					store[i] = Value.ofRef(new Box(Value.ofFloat(b.v.toFloat() + 1), b.tag));
				} else {
					var b:Box = cast v.toDynamic();
					b.v = Value.ofFloat(b.v.toFloat() + 1);
				}
				garbage = new Box(Value.ofRef([i, round]), i);
			}
			if (round % 10 == 9) hxmc.NativeGc.collect(true);
		}
		var total = 0.0;
		for (i in 0...n) {
			var v = store[i];
			if (i % 3 == 0) {
				var b:Box = cast v.toDynamic();
				check("old box " + i, v.isRef() && b.tag == i && b.v.isFloat() && b.v.floatValue() == i + 40.5);
				total += b.v.floatValue();
			} else if (i % 3 == 1) {
				check("old int " + i, v.isInt() && v.intValue() == i + 40);
				total += v.intValue();
			} else {
				check("old float " + i, v.isFloat() && v.floatValue() == i * 0.25 + 40);
				total += v.floatValue();
			}
			var b = boxes[i];
			check("box field " + i, b.tag == i && (i % 2 == 0 ? b.v.isInt() && b.v.intValue() == -i : Std.string(b.v.toDynamic()) == "b" + i));
		}
		Sys.println(total + " " + (garbage != null));
		Sys.println(bad == 0 ? "ok" : bad + " failed");
	}
}
