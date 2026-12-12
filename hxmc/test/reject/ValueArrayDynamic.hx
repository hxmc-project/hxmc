// A NativeArray<hxmc.Value> (so a Vector<Value>) holds tagged words, which
// Dynamic's readers would take as references: it is seen as no other type
// (docs/plans/value.md).
// expect: holds tagged words: it cannot be converted to or from another type
class ValueArrayDynamic {
	static function main() {
		var v = new haxe.ds.Vector<hxmc.Value>(2);
		var d:Dynamic = v;
		trace(d);
	}
}
