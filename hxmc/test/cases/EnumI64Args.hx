// An enum constructor's hxmc.I64 argument printed and read back as a value
// (Dyn.ctorValue boxes it by its field kind, as boxSlot does), not taken
// for a reference: Std.string of such a value crashed.
import hxmc.I64;

enum Wide {
	One(x:I64);
	Mixed(a:Int, b:I64, c:Float, d:String);
}

class EnumI64Args {
	static function main() {
		var big:I64 = (1 : I64) << 40;
		Sys.println(Std.string(One(big)));
		Sys.println(Std.string(One((-7 : I64))));
		Sys.println(Std.string(Mixed(3, big + 1, 1.5, "s")));
		Sys.println(Std.string([One(big), Mixed(0, (0 : I64), 0.0, null)]));
		var p:Array<Dynamic> = Type.enumParameters(Mixed(3, big, 1.5, "s"));
		Sys.println(Std.string(p[1]));
		Sys.println(Type.enumEq(One(big), One(big)) + " " + Type.enumEq(One(big), One(big + 1)));
	}
}
