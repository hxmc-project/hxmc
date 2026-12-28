// a class's name, written only where code asks a class it knows (Type.getClassName): of Type.getClass(this), the
// class's and those extending it; of a class named outright, its own; a class nothing asks has none
// output has: static [$hx.name] = "Animal";
// output has: static [$hx.name] = "Dog";
// output has: static [$hx.name] = "Tool";
// output lacks: [$hx.name] = "Plain"
// output lacks: [$hx.name] = "ClassNames"
class Animal {
	public function new() {}

	public function kind() return Type.getClassName(Type.getClass(this));
}

class Dog extends Animal {}

class Plain {
	public function new() {}
}

class Tool {
	public static function id() return 1;
}

class ClassNames {
	static function main() {
		trace(new Animal().kind(), new Dog().kind(), Type.getClassName(Tool), Tool.id());
		trace(new Plain() != null);
	}
}
