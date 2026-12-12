// hxmc.Value against Dynamic (and Float where a number alone fits): numbers
// stored into storage that lives long, where a Dynamic's box costs the
// barrier and the copies each minor collection makes (docs/plans/value.md).
// Each pair prints the same checksum. Not a corpus case (times vary); built
// and run by hand:
//   bin/hxmc/hxmc -cp hxmc/test/micro -main ValueBench -cp bin/hxmc/std --custom-target hxmc=bin/valuebench
//   bin/valuebench [steps] [runs] [kind]   (default 20000000 steps, 7 runs, every kind)
// kind: fieldF, fieldD, fieldV (a number field of 1024 old objects: Float,
// Dynamic, Value), mixedD, mixedV (a vector of 1024 old slots, one in four an
// object, the others numbers updated), envD, envV (DynInterpBench's env: an
// old Array<Dynamic>, a Vector<Value>), interpD, interpV (DynInterpBench's
// stack machine: its stack and numbers Dynamic, or Value), stressD, stressV
// (a vector of 262144 old slots, numbers and objects, rewritten under an
// allocation of garbage that collects often: what survives, checked).
// Prints per kind the least ns per step of the runs, the bytes allocated
// per step, and the minor and major collections and pause of one run.
import hxmc.Value;

class Cell {
	public var n:Float;
	public var d:Dynamic;
	public var v:Value;

	public function new(n:Float) {
		this.n = n;
		this.d = n;
		this.v = Value.ofFloat(n);
	}
}

class ValueBench {
	static var KINDS = ["fieldF", "fieldD", "fieldV", "mixedD", "mixedV", "envD", "envV", "interpD", "interpV", "stressD", "stressV"];

	static function main() {
		var args = Sys.args();
		var steps = args.length > 0 ? Std.parseInt(args[0]) : 20000000;
		var runs = args.length > 1 ? Std.parseInt(args[1]) : 7;
		var kinds = args.length > 2 ? [args[2]] : KINDS;
		var best = new Map<String, Float>();
		var stats = new Map<String, String>();
		for (r in 0...runs)
			for (k in kinds) {
				hxmc.NativeGc.collect(true);
				var b0 = hxmc.GcStats.bytesAllocated(), mi0 = hxmc.GcStats.minorCollections(), ma0 = hxmc.GcStats.majorCollections(),
					p0 = hxmc.GcStats.totalPause();
				var t0 = Sys.time();
				var sum = run(k, steps);
				var dt = Sys.time() - t0;
				var ns = dt * 1e9 / steps;
				if (!best.exists(k) || ns < best.get(k)) best.set(k, ns);
				if (r == 0)
					stats.set(k, 'sum $sum, ${round((hxmc.GcStats.bytesAllocated() - b0) / steps)} B/step, '
						+ '${hxmc.GcStats.minorCollections() - mi0} minor, ${hxmc.GcStats.majorCollections() - ma0} major, '
						+ '${round((hxmc.GcStats.totalPause() - p0) * 1000)} ms paused');
			}
		for (k in kinds)
			Sys.println('$k: ${round(best.get(k))} ns/step (${stats.get(k)})');
	}

	static function round(x:Float):Float
		return Math.round(x * 100) / 100;

	static function run(k:String, steps:Int):Float
		return switch k {
			case "fieldF": fieldF(steps);
			case "fieldD": fieldD(steps);
			case "fieldV": fieldV(steps);
			case "mixedD": mixedD(steps);
			case "mixedV": mixedV(steps);
			case "envD": envD(steps);
			case "envV": envV(steps);
			case "interpD": interpD(steps);
			case "interpV": interpV(steps);
			case "stressD": stressD(steps);
			case "stressV": stressV(steps);
			case _: throw "kind: " + KINDS.join(", ");
		}

	// 1024 objects made old (a major collection after they are made)
	static function cells():haxe.ds.Vector<Cell> {
		var cs = new haxe.ds.Vector<Cell>(1024);
		for (i in 0...1024)
			cs[i] = new Cell(i + 0.5);
		hxmc.NativeGc.collect(true);
		return cs;
	}

	static inline function next(x:Float):Float
		return x > 1e6 ? 0.5 : x + 0.25;

	// ---- a number field of an old object

	static function fieldF(steps:Int):Float {
		var cs = cells();
		for (i in 0...steps) {
			var c = cs[i & 1023];
			c.n = next(c.n);
		}
		var s = 0.0;
		for (c in cs) s += c.n;
		return s;
	}

	static function fieldD(steps:Int):Float {
		var cs = cells();
		for (i in 0...steps) {
			var c = cs[i & 1023];
			c.d = next(c.d);
		}
		var s = 0.0;
		for (c in cs) s += c.d;
		return s;
	}

	static function fieldV(steps:Int):Float {
		var cs = cells();
		for (i in 0...steps) {
			var c = cs[i & 1023];
			c.v = Value.ofFloat(next(c.v.toFloat()));
		}
		var s = 0.0;
		for (c in cs) s += c.v.toFloat();
		return s;
	}

	// ---- a vector of old slots, one in four an object, the others numbers

	static function mixedD(steps:Int):Float {
		var cs = cells();
		var s = new haxe.ds.Vector<Dynamic>(1024);
		for (i in 0...1024)
			s[i] = (i & 3) == 0 ? (cs[i] : Dynamic) : (i + 0.5 : Dynamic);
		hxmc.NativeGc.collect(true);
		var sum = 0.0;
		for (i in 0...steps) {
			var k = (i * 7) & 1023;
			var v:Dynamic = s[k];
			if (Std.isOfType(v, Float)) s[k] = next(v) else sum += (v : Cell).n;
		}
		for (i in 0...1024)
			if (Std.isOfType(s[i], Float)) sum += s[i];
		return sum;
	}

	static function mixedV(steps:Int):Float {
		var cs = cells();
		var s = new haxe.ds.Vector<Value>(1024);
		for (i in 0...1024)
			s[i] = (i & 3) == 0 ? Value.ofRef(cs[i]) : Value.ofFloat(i + 0.5);
		hxmc.NativeGc.collect(true);
		var sum = 0.0;
		for (i in 0...steps) {
			var k = (i * 7) & 1023;
			var v = s[k];
			if (v.isNumber()) s[k] = Value.ofFloat(next(v.toFloat())) else sum += (cast v.toDynamic() : Cell).n;
		}
		for (i in 0...1024)
			if (s[i].isNumber()) sum += s[i].toFloat();
		return sum;
	}

	// ---- DynInterpBench's env: results stored in an old environment

	static function envD(steps:Int):Float {
		var e:Array<Dynamic> = [for (i in 0...1024) i + 0.5];
		hxmc.NativeGc.collect(true);
		for (k in 0...steps) {
			var v:Float = e[(k + 1) & 1023];
			e[k & 1023] = v > 1e6 ? 0.5 : v + 0.25;
		}
		return e[0];
	}

	static function envV(steps:Int):Float {
		var e = new haxe.ds.Vector<Value>(1024);
		for (i in 0...1024)
			e[i] = Value.ofFloat(i + 0.5);
		hxmc.NativeGc.collect(true);
		for (k in 0...steps) {
			var v = e[(k + 1) & 1023].toFloat();
			e[k & 1023] = Value.ofFloat(v > 1e6 ? 0.5 : v + 0.25);
		}
		return e[0].toFloat();
	}

	// ---- DynInterpBench's stack machine (steps: instructions)

	// (((x * 3 + 1.25) - x / 2) * 0.5 + i) as 9 - that, % 7, + 1, the operands
	// pushed as they come; true swaps the top two (DynInterpBench's program
	// swaps with one value on its stack, reading below it: here 9 is pushed first)
	static var PROG:Array<Dynamic> = ["x", 3, "*", 1.25, "+", "x", 2, "/", "-", 0.5, "*", "i", "+", 9, true, "-", 7, "%", 1, "+"];

	static function interpD(steps:Int):Float {
		var prog = PROG;
		var stack:Array<Dynamic> = [for (_ in 0...16) null];
		var acc:Dynamic = 0;
		var x:Dynamic = 1.5;
		for (r in 0...Std.int(steps / prog.length)) {
			var sp = 0;
			for (ins in prog) {
				if (Std.isOfType(ins, Int) || Std.isOfType(ins, Float)) {
					stack[sp++] = ins;
				} else if (Std.isOfType(ins, String)) {
					switch (ins : String) {
						case "x":
							stack[sp++] = x;
						case "i":
							stack[sp++] = r & 1023;
						case op:
							var b = stack[--sp], a = stack[--sp];
							stack[sp++] = arithD(op, a, b);
					}
				} else if (Std.isOfType(ins, Bool)) {
					var t = stack[sp - 1];
					stack[sp - 1] = stack[sp - 2];
					stack[sp - 2] = t;
				}
			}
			acc = arithD("+", acc, stack[0]);
			if (Std.isOfType(acc, Float) && acc > 1e6) acc = 0;
		}
		return acc;
	}

	static function arithD(op:String, a:Dynamic, b:Dynamic):Dynamic {
		if (Std.isOfType(a, Int) && Std.isOfType(b, Int)) {
			var x:Int = a, y:Int = b;
			return switch op {
				case "+": x + y;
				case "-": x - y;
				case "*": x * y;
				case "/": x / y;
				case "%": x % y;
				case _: throw op;
			}
		}
		var x:Float = a, y:Float = b;
		return switch op {
			case "+": x + y;
			case "-": x - y;
			case "*": x * y;
			case "/": x / y;
			case "%": x % y;
			case _: throw op;
		}
	}

	// the same machine over Values: its program decoded once (as an
	// interpreter's constants are), its stack a Vector<Value>
	static function interpV(steps:Int):Float {
		var prog = new haxe.ds.Vector<Value>(PROG.length);
		for (i in 0...PROG.length)
			prog[i] = Value.ofDynamic(PROG[i]);
		var n = PROG.length;
		var stack = new haxe.ds.Vector<Value>(16);
		var acc = Value.ofInt(0);
		var x = Value.ofFloat(1.5);
		for (r in 0...Std.int(steps / n)) {
			var sp = 0;
			for (pc in 0...n) {
				var ins = prog[pc];
				if (ins.isNumber()) {
					stack[sp++] = ins;
				} else {
					var o:Dynamic = ins.toDynamic();
					if (Std.isOfType(o, String)) {
						switch (o : String) {
							case "x":
								stack[sp++] = x;
							case "i":
								stack[sp++] = Value.ofInt(r & 1023);
							case op:
								var b = stack[--sp], a = stack[--sp];
								stack[sp++] = arithV(op, a, b);
						}
					} else if (Std.isOfType(o, Bool)) {
						var t = stack[sp - 1];
						stack[sp - 1] = stack[sp - 2];
						stack[sp - 2] = t;
					}
				}
			}
			acc = arithV("+", acc, stack[0]);
			if (acc.isFloat() && acc.floatValue() > 1e6) acc = Value.ofInt(0);
		}
		return acc.toFloat();
	}

	// (as Std.isOfType(v, Int) of Dynamic: a whole Float in Int's range too)
	static inline function intLike(v:Value):Bool
		return v.isInt() || (v.isFloat() && Math.abs(v.floatValue()) < 2147483648.0 && Std.int(v.floatValue()) == v.floatValue());

	static function arithV(op:String, a:Value, b:Value):Value {
		if (intLike(a) && intLike(b)) {
			var x = a.toInt(), y = b.toInt();
			return switch op {
				case "+": Value.ofInt(x + y);
				case "-": Value.ofInt(x - y);
				case "*": Value.ofInt(x * y);
				case "/": Value.ofFloat(x / y);
				case "%": Value.ofInt(x % y);
				case _: throw op;
			}
		}
		var x = a.toFloat(), y = b.toFloat();
		return Value.ofFloat(switch op {
			case "+": x + y;
			case "-": x - y;
			case "*": x * y;
			case "/": x / y;
			case "%": x % y;
			case _: throw op;
		});
	}

	// ---- long-lived storage under collections: 262144 old slots (one in
	// eight an object), rewritten while garbage is allocated (a Cell of
	// garbage per step); the objects' fields checked at the end

	static inline var SLOTS = 262144;

	static function stressD(steps:Int):Float {
		var s = new haxe.ds.Vector<Dynamic>(SLOTS);
		for (i in 0...SLOTS)
			s[i] = (i & 7) == 0 ? (new Cell(i) : Dynamic) : (i + 0.5 : Dynamic);
		hxmc.NativeGc.collect(true);
		var garbage:Cell = null;
		for (i in 0...steps) {
			var k = (i * 0x9E3779B1) & (SLOTS - 1);
			var v:Dynamic = s[k];
			if (Std.isOfType(v, Float)) s[k] = next(v) else if ((i & 63) == 0) s[k] = new Cell((v : Cell).n + 1);
			garbage = new Cell(i);
		}
		var sum = garbage.n * 0;
		for (i in 0...SLOTS) {
			var v:Dynamic = s[i];
			if (Std.isOfType(v, Float)) sum += v else {
				var c:Cell = v;
				if (c.v.toFloat() != c.n) throw "corrupt cell " + i;
				sum += c.n;
			}
		}
		return sum;
	}

	static function stressV(steps:Int):Float {
		var s = new haxe.ds.Vector<Value>(SLOTS);
		for (i in 0...SLOTS)
			s[i] = (i & 7) == 0 ? Value.ofRef(new Cell(i)) : Value.ofFloat(i + 0.5);
		hxmc.NativeGc.collect(true);
		var garbage:Cell = null;
		for (i in 0...steps) {
			var k = (i * 0x9E3779B1) & (SLOTS - 1);
			var v = s[k];
			if (v.isNumber()) s[k] = Value.ofFloat(next(v.toFloat())) else if ((i & 63) == 0) s[k] = Value.ofRef(new Cell((cast v.toDynamic() : Cell).n + 1));
			garbage = new Cell(i);
		}
		var sum = garbage.n * 0;
		for (i in 0...SLOTS) {
			var v = s[i];
			if (v.isNumber()) sum += v.toFloat() else {
				var c:Cell = cast v.toDynamic();
				if (c.v.toFloat() != c.n) throw "corrupt cell " + i;
				sum += c.n;
			}
		}
		return sum;
	}
}
