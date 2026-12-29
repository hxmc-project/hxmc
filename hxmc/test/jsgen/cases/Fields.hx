// what -D js.minify.fields must keep (bundled-fields): a @:keep method that only JavaScript calls, on an instance
// of a class it is given (Fields.mjs, as React calls componentDidMount); fields that a string names for reflection,
// passed along to it (not `Reflect.field`'s own argument), of an instance, a class and a structure that went into
// Dynamic; a field JavaScript reads that the code cannot show, named by -D js.minify.fields.except. (No
// `Type.resolveClass` here: it would keep every class's field a string names.)
// fields defines: js.minify.fields.except=other,secret
@:jsRequire("../../../../../hxmc/test/jsgen/cases/Fields.mjs")
extern class Outside {
	static function mount(cls:Dynamic):String;
	static function peek(o:Dynamic):String;
}

class Mounted {
	public function new() {}

	@:keep function mounted() return "mounted";
}

class Holder {
	public static var label = "label";

	public var value = "held";

	public function new() {}
}

class Secret {
	public var secret = "hidden";

	public function new() {}
}

// (a field of the same name, never in Dynamic: it may be renamed)
class Plain {
	public var value = "plain";

	public function new() {}
}

class Fields {
	static function field(o:Dynamic, name:String) return Reflect.field(o, name);

	static function main() {
		trace(Outside.mount(Mounted));
		var s = new Secret();
		trace(Outside.peek(s) + " " + s.secret);
		// (read directly too, or dce=full drops them)
		var h = new Holder();
		trace(h.value + " " + Holder.label);
		var held:Dynamic = h;
		var cls:Dynamic = Holder;
		var anon:Dynamic = {value: "anon"};
		trace(field(held, "value"), field(cls, "label"), field(anon, "value"), new Plain().value);
	}
}
