# Plans: hxmc.Value, a tagged word as an opt-in type

`hxmc.Value` (hxmc/std/hxmc/Value.hx) is a 64-bit value that holds a
reference, an Int or a Float without a box. It is the word a type
parameter's value already is ([Values of type
parameters](../hxmc.md#values-of-type-parameters), issue #127), given a
name so a program can store numbers in fields, vectors, arguments and
results without allocating. Dynamic and every other type keep their
representation. The first user is an interpreter or JIT for a dynamic
language (helder's JavaScript engine); nothing in it is JavaScript's.

This follows PR #251 (closed) and issue #248. #248 proposed this encoding
for Dynamic itself. #251 measured that and found it would be wrong as a
whole: the runtime reads Dynamic as an address in many places (216
`Mem.addr` calls in 23 files of the std, 87 reads of a type index),
FnLower has 149 conversion sites to and from Dynamic, and identity would
change (two boxes of 1.5 are two `ObjectMap` keys). A partial switch is
worse than none. It proposed this opt-in type instead.

## The word

Stable: code generated at run time may read and write it.

| Word | Value |
| --- | --- |
| `0x0000_pppp_pppp_pppp` | a reference: null is 0, every address is below 2^48 |
| `0x0002_0000_0000_0000` to `0xFFF2_0000_0000_0000` | a Float: its bits plus 2^49; NaN made canonical first (`0x7FFA_0000_0000_0000`) |
| `0xFFFF_0000_xxxx_xxxx` | an Int: its 32 bits under the prefix 0xFFFF |

A number is a word at or above 2^49 (`Value.doubleOffset()`), a reference
one below. A Bool is its static box and an Int64 a box: both references.

**A decision for the user: this layout, or JavaScriptCore's exactly.**
helder's C target (apps/js/jitdb/target/acorn-words.c) uses JSC's layout:
Int prefix 0xFFFE, null 0x02, false 0x06, true 0x07, undefined 0x0A as
small immediates. hxmc's differs in the Int prefix (0xFFFF), in null (0)
and in having no immediates (a Bool is a reference to a static box).

- **Keep hxmc's (what the prototype does).** helder maps its constants
  onto it: Int prefix 0xFFFF, null 0, booleans and undefined as
  references to static objects it owns. Cost: testing for a boolean or
  undefined compares against an address (a RIP-relative `lea` in compiled
  code, a constant loaded from a table in code generated at run time)
  rather than an immediate. Every existing program keeps its bytes.
- **Change hxmc to JSC's.** Every generic program's code changes
  (`Tag`/`Untag` constants and null tests), and Bool's representation
  in type parameters changes. A large change for a constant that helder
  can keep in a table.
- **Later, if wanted:** reserve words below the first page (1 to 4095)
  as constants a language defines. The collector already skips them (not
  in any heap range); `RT_VERIFY`'s heap walk would need to accept them.
  This gives helder immediates without changing anything existing.

## What is reused, and what changed

Almost all of it was there for type parameters. The changes, per component:

| Component | Reused as it is | Changed for Value |
| --- | --- | --- |
| Encoding (`Tag`, `Untag`, `MemLower.tagFrom`/`untagTo`) | all of it: branchless encode, inline decode with cold calls | `untagTo` to `RVal`: `MemLower.valueOf`, decodes a box of a number (33 lines) |
| IR (`Ir.Ref`) | `RTag`'s rules (`isWord`, repr `t`) | a kind `RVal`: the same word, but a number is never a box (7 lines) |
| Lowering (`Lower`, `FnLower`) | type parameters' conversions | `hxmc.Value` → `TRef(RVal)`; `NativeArray<Value>` holds words; conversions into Value decode boxes; constructors; `Mem.wordBits`/`bitsWord` (54 lines) |
| Collector | everything: a number's word is ≥ 2^49, outside every heap range; class fields of kind `t`; `NativeArray` storage type 24 scanned as references; shadow-stack slots for word locals (`Roots`, `Ir.isRef`) | nothing |
| Write barrier (`MemLower.setPtr`) | as it is: a number never looks young, so storing one costs a `sub`/`cmp`/`jae` and no remembered-set entry | nothing |
| Checks (`TagCheck`, `-D hxmc.verify-tags`, `RT_VERIFY=1`) | as they are | `TagCheck` accepts words in `hxmc_narray_set_p`/`hxmc_narray_lit` of a word array (14 lines) |
| Facts, effects, fingerprints | | `Untag` to `RVal` is not a GC point; patterns name `RVal` (8 lines) |

In all: 121 lines added to the compiler and 18 changed, 139 lines of std
(Value.hx; 4 in Mem.hx), 601 of tests and benchmark. No runtime change.

### The invariant: a Value's number is always a word

A type parameter's word may be a box (a number that went through Dynamic
is taken as it is). A Value's never is: where a Value is taken from a
type that may hold a box (Dynamic, a type parameter's value, `Null<Int>`,
an anonymous structure's field, generic storage), `FnLower.coerce` emits
`EUntag(TRef(RVal), x)`, which `MemLower.valueOf` lowers inline:

```
res = w
if (w - 1 <u 2^49 - 1)                  // a reference, not null
  ti = type index of w
  if ti == T_BOXINT:   res = tag(int at w)      (cold)
  elif ti == T_BOXFLOAT: res = tag(float at w)  (cold)
```

No allocation, no GC point. A concrete reference (a class, enum,
String) is taken as it is. A function typed with Value that generic code
calls receives the signature's word (`Program.sig` normalizes `RVal` to
`RTag`) and converts it on entry, so it decodes too. So the tag tests are
complete, and code generated at run time may rely on them.

## The API

```haxe
@:coreType abstract hxmc.Value {
  static function ofInt(v:Int):Value;        // compiler-lowered: the argument converted first
  static function ofFloat(v:Float):Value;    // (ofFloat(0) of an Int literal is a Float)
  static function ofBool(v:Bool):Value;      // its static box
  static function ofRef(v:Dynamic):Value;    // a box of a number decoded
  static inline function ofDynamic(v:Dynamic):Value;

  inline function isInt():Bool;     // !(bits <u 0xFFFF<<48)
  inline function isFloat():Bool;   // bits - 2^49 <u (0xFFFF<<48) - 2^49
  inline function isNumber():Bool;  // !(bits <u 2^49)
  inline function isRef():Bool;     // bits <u 2^49 (null included)
  inline function isNull():Bool;    // bits == 0

  inline function intValue():Int;     // unchecked: the low 32 bits
  inline function floatValue():Float; // unchecked: bits - 2^49 as a Float
  inline function toInt():Int;        // checked, as a type parameter's (Float truncated)
  inline function toFloat():Float;
  inline function toBool():Bool;
  inline function toDynamic():Dynamic;  // a number boxed

  inline function bits():I64;
  @:hxmc.unsafe static inline function ofBits(b:I64):Value;
  static inline function same(a:Value, b:Value):Bool;  // the words
  static inline function doubleOffset():I64;           // 2^49
  static inline function intTag():I64;                 // 0xFFFF << 48
}
```

`==` is a type parameter's (numbers by value, `3 == 3.0`, NaN unequal):
the language on top decides its own equality with `same`, the tests and
the accessors.

## Storage

| Where | Holds | Storing a number |
| --- | --- | --- |
| locals, arguments, results, captures | words | no allocation |
| class fields (`var v:Value`) | words (field kind `t`) | no allocation |
| `hxmc.NativeArray<Value>`, `haxe.ds.Vector<Value>` | words (storage type 24, scanned as references) | no allocation |
| enum arguments, generic class fields (`T` = Value) | words | no allocation |
| `Array<Value>`, `Map<K, Value>` values | Dynamic, as for any `T` | boxed; decoded when read back |

A `NativeArray<Value>` (so a `Vector<Value>`) is never seen as another
type: the compiler refuses converting it to Dynamic, to `NativeArray<T>`
or an Array (reject/ValueArrayDynamic, ValueArrayGeneric). `Vector.blit`
between two of them is allowed (`NArray.move`).

**Next: `Array<Value>` of words.** A storage kind for arrays (and Map
values) of words would need the runtime's Array to know an element kind
for `t` (`AK_WORD`): its reads, `push`, `sort`'s adapters, `Reflect` and
`Std.string`. Not in this prototype; until then an engine keeps its
values in a `Vector<Value>` it grows itself.

## Code size

- **Programs that do not use Value: identical bytes.** The corpus cases
  built with main's tool and std and with this branch's: see
  [Verification](#verification). Value.hx is loaded only when a program
  names it; the `Mem` intrinsics are generic, so Mem.hx does not load it.
- **Programs that do**, per function (ValueBench, `-debug`'s symbols):

| Kernel | Dynamic | Value | |
| --- | --- | --- | --- |
| field | 440 B | 565 B | +28% (inline encode instead of a call to `hx_box_float`) |
| mixed | 1116 B | 1322 B | +18% |
| env | 911 B | 1006 B | +10% |
| stress | 2452 B | 2842 B | +16% |
| interp | 5644 B | 2268 B | −60% (Dynamic's loop; its arithmetic: 1418 B against 1656 B, +17%) |

The encode is the larger part: 17 instructions, 12 of them the branchless
NaN canonicalisation (see [Code generation](#code-generation-next)).

## Benchmarks

hxmc/test/micro/ValueBench.hx, each kernel in a Dynamic and a Value
version (`bin/valuebench [steps] [runs] [kind]`): least ns per step over
the runs, bytes allocated per step (`GcStats.bytesAllocated`), minor and
major collections and their pause.

Linux x86-64, 4 CPUs, a loaded machine (load average about 17: other
builds running), so the times are noisy and the ratios are what to read;
20 M steps, least of 7 runs (stress: 4 M steps, least of 5):

| Kernel | Dynamic | Value | Float | Dynamic allocates | Value allocates |
| --- | --- | --- | --- | --- | --- |
| field | 7.95 ns | 4.64 ns | 1.70 ns | 16 B/step, 76 minor, 6.3 ms paused | 0 B, 0 minor |
| mixed | 10.70 ns | 4.80 ns | | 12 B/step, 57 minor, 5.5 ms | 0 B, 0 minor |
| env | 6.65 ns | 3.68 ns | | 16 B/step, 76 minor, 2.1 ms | 0 B, 0 minor |
| interp | 34.24 ns | 25.88 ns | | 8.8 B/step, 41 minor, 34.9 ms | 0 B, 0 minor |
| stress | 128.74 ns | 35.27 ns | | 66.4 B/step, 251 ms paused | 49.7 B/step (the garbage both allocate), 14.6 ms paused |

Each pair prints the same checksum. In stress, Value's only allocation
is the deliberate garbage: the numbers in the 262 144 old slots add none,
and the old slots holding numbers give the collector nothing to trace or
remember (pause 251 ms → 14.6 ms). An earlier run on a less loaded machine
(before `RVal`; the loops' code is the same): field 3.54 → 2.35 ns, mixed
3.86 → 2.25, env 4.11 → 2.30, interp 19.14 → 16.31, stress 79.4 → 22.5.


- **field**: a Float field of 1024 old objects updated in turn (Value:
  a `Value` field; a `Float` field for reference).
- **mixed**: a vector of 1024 old slots, one in four an object, read by
  kind and written back.
- **env**: an environment of 1024 old slots, each updated from its
  neighbour (an interpreter's variables).
- **interp**: DynInterpBench's stack machine (its program fixed: main's
  swaps with one value on the stack and reads below it).
- **stress**: a vector of 262 144 old slots, numbers and objects,
  rewritten while garbage is allocated (the same in both versions), so
  collections are frequent; what survives is checked.

## Code generation (next)

objdump of `envV`'s loop (55 instructions a step, all inline; calls only
on cold paths) shows what is left. Each changes generic programs' bytes
too, so each is its own change, measured on the corpus:

- **NaN canonicalisation** branchless: 12 of the encode's 17 instructions
  (`ucomisd`, `setne`, `setp`, `or`, `neg`, `xor`, `and`, `xor`). A
  `ucomisd x, x; jp cold` is 2.
- **The decode recomputes `w + 0xFFFE<<48`** after the test computed it
  (a second `movabs` and `add`): the test's sum reused.
- **The barrier for a freshly encoded number**: the store's young test
  (`sub`/`cmp`/`jae`) is dead when the value is known to be a number,
  and the previous value's load is dead outside the low-latency mode.
- **64-bit constants** (`movabs`) hoisted out of loops.
- `toDynamic` after `isNumber` re-tests the tag: the facts of a tag test
  are not used by `Opt` yet.

## Machine code

`mixedV`'s loop (`bin/valuebench-g`, objdump -M intel), a slot of an old
`Vector<Value>` read, tested, decoded, a Float encoded and stored:

```
mov    r8,QWORD PTR [rdi+rdx*8]      ; v = s[k] (no bounds check: k & 1023, length 1024)
movabs rsi,0x2000000000000
cmp    r8,rsi                        ; v.isNumber(): bits >=u 2^49
jae    number
...                                  ; a reference: (cast v.toDynamic() : Cell).n
number:
movabs rsi,0xfffe000000000000
mov    r9,r8
movabs r10,0xfffd000000000000
add    r9,rsi
cmp    r9,r10                        ; v.toFloat(): a Float's word?
jae    cold                          ;   (an Int's or a reference: hx_tag_float, cold)
movabs rsi,0xfffe000000000000
add    r8,rsi                        ; bits - 2^49
movq   xmm0,r8                       ; the Float
...                                  ; next(v)
movabs rsi,0x2000000000000           ; Value.ofFloat: bits + 2^49,
movq   r8,xmm0                       ;   NaN made canonical without a branch
add    r8,rsi
ucomisd xmm0,xmm0
setne / setp / or / neg / movabs 0x7ffa000000000000 / xor / and / xor
mov    rax,QWORD PTR [r9+r11*8]      ; the barrier: the previous value,
mov    QWORD PTR [r9+r11*8],r10      ;   the store,
sub    rdi,rsi / cmp rdi,rdx / jae done   ;   a young value? a number never is
```

No call on the hot path; `Dynamic`'s loop calls `hx_box_float` each step.
A decode of a box (`MemLower.valueOf`, here `ofRef` of a `Cell`):

```
movabs r10,0x1ffffffffffff
lea    rax,[r11-0x1]
cmp    rax,r10                       ; a reference, not null?
jae    done
movzx  r10d,WORD PTR [r11-0x8]       ; its type index
cmp    r10d,0x2 / je int_box         ; (cold blocks: the number's word)
cmp    r10d,0x3 / je float_box
```

## Verification

- **Tests.** The corpus case ValueWords (golden output): the words of
  each kind, the tests, the conversions, boxes decoded from a cast, an
  `Array<Value>`, a `Map`, a type parameter and a function called by
  generic code; arguments, captures, generic fields, enum arguments,
  vectors (`blit`, a literal); no allocation over 100 000 stores; old
  storage through minor and major collections. Native, `-D
  hxmc.verify-tags` and wasm32-wasi, each with `RT_VERIFY=1` (its heap
  walk checks every reference slot). Two reject cases.
- **Allocation.** `GcStats.bytesAllocated` deltas: in ValueWords (0 for
  100 000 number stores), and per step in ValueBench.
- **Machine code.** objdump of a `-debug` build's kernels
  (`F_ValueBench_envV` and the others): the loops have no call outside
  cold blocks.
- **Byte identity.** Every corpus case built with main's tool and std
  and with this branch's, the std at the same path (trap locations name
  source paths), each tool with its own cache, the executables compared.
  Result: 253 cases identical, none different (72 not built by
  either: they need the harness's flags, C sources or targets; ValueWords
  builds only with this branch). And `make fixpoint`: the compiler built by
  itself, byte-identical.

## A helder experiment

Not done here. What it would use, concretely.

**The API helder calls** (all inline but the constructors' encode, which
is inline too): `Value.ofInt`, `ofFloat`, `ofRef` (an object, a string,
a function: as it is), `isInt`, `isFloat`, `isNumber`, `isRef`, `isNull`,
`intValue`, `floatValue` (unchecked, after a test), `toDynamic` where a
Haxe API wants Dynamic, `same` for identity, `bits`/`ofBits` (unsafe) to
hand words to and from generated code. `undefined`, `true` and `false`:
three static objects the engine owns, compared by `same` (or, with the
extension above, reserved small words).

**Storage it would replace.** `Slots.refs`/`nums`/`tags` (three parallel
arrays: a reference, a Float and a flag per slot) become one array of
words; an object's slots and `JsArray`'s dual storage become
`Vector<Value>`; a register or argument of unknown kind becomes a
`Value`. One load reads a slot of any kind, one store writes one.

**How MirJit's code reads and writes a word** (the layout is the contract,
above; MirJit emits Mir, so these are Mir operations on an `I64`):

- *Read* a slot: `load.i64 [base + 8*i]` (a `Vector<Value>` is its
  `NativeArray`: the reference points at element 0, 8 bytes each, the
  length a 32-bit word at -4, the header at -8 (storage type 24); a
  class field of type Value at its field offset, 8 bytes).
- *Test*: Int `w >=u 0xFFFF<<48`; Float `(w - 2^49) <u (0xFFFF<<48) - 2^49`; number `w >=u 2^49`; reference
  `w <u 2^49`; null `w == 0`; a specific object `w == address`.
- *Decode*: Int `trunc.i32 w`; Float `bitcast.f64 (w - 2^49)`;
  reference: `w` is the address.
- *Encode*: Int `(0xFFFF<<48) | zext.i64 i`; Float `bitcast.i64 f + 2^49`
  after making NaN canonical (`f != f` → `0x7FFA_0000_0000_0000`; a NaN
  with other bits would read as a reference or an Int); reference: the
  address.
- *Store*: as any reference store, through the barrier (MemLower's
  `setPtr`: store, then `w - young_start <u young_size` and the
  container's test; for the low-latency collector the previous value is
  marked). A word known to be a number may skip the barrier: it is never
  young and never marked. A store into a frame slot on the shadow stack
  needs no barrier (`Slots.Refs` already relies on this).

**The GC and shadow-stack contract.**

- A reference slot (a Value field, a `Vector<Value>` element, a
  shadow-stack slot, an `Array`/`Dynamic` slot) may hold any word of the
  table. The collector forwards only addresses in its regions
  (`Gc.inYoung`, `inFrom`); a word ≥ 2^49 is outside all of them and
  left as it is. So generated code may keep numbers in the same frame
  slots it keeps references in: the shadow-stack window `Slots.refs`
  already is (`rt_sp`), scanned and moved by each collection.
- What generated code must not do: hold a reference only in a register
  across a GC point (an allocation, a call that may allocate) without a
  shadow-stack slot or a reload, as for any reference today; store a
  NaN that is not canonical; store an address that is not a live
  object's (an interior pointer, a freed one) in a slot the collector
  scans. `RT_VERIFY=1`'s heap walk catches the last two (it accepts only
  null, addresses, Int words, Floats and the canonical NaN).
- Numbers need no remembered-set entry and no marking: a number stored in
  an old object costs the store and a compare.

**What to measure**, before any wider migration: the same kernels both
ways on helder's benchmark set (startup, steady state, memory, minor
collections and pauses), first on one structure (a frame's slots, or
`JsArray`'s elements), with the allocation counters
(`GcStats.bytesAllocated`) and objdump of MirJit's output.

For the longer term (an interpreter feeding one MirJit with fast and
optimizing budgets), the word is the shared value representation: the
interpreter, both budgets and their deoptimization read the same slots,
so nothing converts at a tier boundary, and a bail writes registers back
as words without allocating.
