package hxmc;

import hxmc.unsafe.Mem;

/**
	A value of 64 bits that holds a reference, an Int or a Float without a
	box: the tagged word a type parameter's value already is on hxmc
	(docs/hxmc.md, "Values of type parameters"; the plan and the measurements:
	docs/plans/value.md). Opt-in: Dynamic and every other type keep their
	representation.

	The word (stable: code generated at run time may read and write it):

	| word | value |
	| --- | --- |
	| `0x0000_pppp_pppp_pppp` | a reference: null is 0, an address is below 2^48 |
	| `0x0002_0000_0000_0000` to `0xFFF2_0000_0000_0000` | a Float: its bits plus 2^49; NaN made canonical first (word `0x7FFA_0000_0000_0000`) |
	| `0xFFFF_0000_xxxx_xxxx` | an Int: its 32 bits under the prefix 0xFFFF |

	So a number is a word at or above 2^49 and a reference one below it. A
	Bool is its static box and an Int64 a box: references.

	Locals, arguments, results, captures and class fields of type Value are
	words, as are the elements of a `hxmc.NativeArray<Value>` and so of a
	`haxe.ds.Vector<Value>`: storing a number allocates nothing, and the
	collector skips a number's word where it scans references. Such an array
	is never seen as another type (Dynamic, `NativeArray<T>`): the compiler
	refuses the conversion. An `Array<Value>` and the values of a `Map` hold
	Dynamic, as for a type parameter: a number is boxed there, and decoded
	when it is read back.

	A Value's number is always a word: where a Value is taken from a type
	that may hold a box (Dynamic, a type parameter's value, `Null<Int>`,
	generic storage), an Int's or a Float's box is decoded, inline, without
	allocating (a function typed with Value, called by generic code, too: it
	decodes its arguments). So the tests, which read the tag alone, are
	complete. The conversions `toInt`, `toFloat` and `toDynamic` take any
	value, as a type parameter's do. Equality is left to the language: `==`
	is a type parameter's (numbers by value, NaN unequal), `same` compares
	the words.
**/
@:coreType abstract Value {
	// (the constructors are the compiler's, FnLower.call: the argument
	// converted to the parameter's type first, which an inline function's
	// cast of its argument would not do: ofFloat(0) of an Int literal)

	/** The word of an Int. **/
	public static function ofInt(v:Int):Value;

	/** The word of a Float (a NaN's is the canonical NaN's). **/
	public static function ofFloat(v:Float):Value;

	/** The word of a Bool: its static box, a reference. **/
	public static function ofBool(v:Bool):Value;

	/**
		The value of a reference: an Int's or a Float's box (from Dynamic) as the
		number's word, any other reference as it is.
	**/
	public static function ofRef(v:Dynamic):Value;

	/** The value of a Dynamic: as `ofRef`. **/
	public static inline function ofDynamic(v:Dynamic):Value
		return ofRef(v);

	/** Whether the word is an Int's. **/
	public inline function isInt():Bool
		return !Mem.ult(bits(), intTag());

	/** Whether the word is a Float's. **/
	public inline function isFloat():Bool
		return Mem.ult(bits() - doubleOffset(), intTag() - doubleOffset());

	/** Whether the word is a number's (an Int's or a Float's). **/
	public inline function isNumber():Bool
		return !Mem.ult(bits(), doubleOffset());

	/** Whether the word is a reference (null included). **/
	public inline function isRef():Bool
		return Mem.ult(bits(), doubleOffset());

	/** Whether the word is null's (0). **/
	public inline function isNull():Bool
		return bits() == (0 : I64);

	/** The Int of an Int's word (any other: its low 32 bits). **/
	public inline function intValue():Int
		return bits().toInt();

	/** The Float of a Float's word (any other: meaningless). **/
	public inline function floatValue():Float
		return Mem.bitsF64(bits() - doubleOffset());

	/**
		The value as an Int: an Int's inline, a Float truncated, a box unboxed
		(as a type parameter's).
	**/
	public inline function toInt():Int
		return cast this;

	/** The value as a Float: a Float's inline, an Int converted, a box unboxed. **/
	public inline function toFloat():Float
		return cast this;

	/** The value as a Bool (as a type parameter's). **/
	public inline function toBool():Bool
		return cast this;

	/** The value as Dynamic: a reference as it is, a number boxed. **/
	public inline function toDynamic():Dynamic
		return cast this;

	/** The word's 64 bits. **/
	public inline function bits():I64
		return Mem.wordBits(this);

	/**
		The value of a word's 64 bits. Unsafe: a reference's must be a live
		object's address or null.
	**/
	@:hxmc.unsafe public static inline function ofBits(b:I64):Value
		return Mem.bitsWord(b);

	/** Whether two values are the same word. **/
	public static inline function same(a:Value, b:Value):Bool
		return a.bits() == b.bits();

	/** The words at or above this are numbers' (2^49). **/
	public static inline function doubleOffset():I64
		return (1 : I64) << 49;

	/** An Int's word is this prefix with its 32 bits. **/
	public static inline function intTag():I64
		return (0xFFFF : I64) << 48;
}
