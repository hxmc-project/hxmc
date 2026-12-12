// A Vector<hxmc.Value> passed where generic code takes a NativeArray of its
// type parameter (elements as Dynamic): refused, as any other view
// (docs/plans/value.md).
// expect: holds tagged words: it cannot be converted to or from another type
class ValueArrayGeneric {
	@:noInline static function first<T>(a:hxmc.NativeArray<T>):T
		return a[0];

	static function main() {
		var v = new hxmc.NativeArray<hxmc.Value>(2);
		trace(first(v));
	}
}
