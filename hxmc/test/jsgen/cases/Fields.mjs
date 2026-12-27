// an ES module of Fields.hx's: code that constructs a class it is given and calls a method by name, as React does
export function mount(cls) { return new cls().mounted(); }
// reads a field of a Haxe object by name, which only -D js.minify.fields.except tells the compiler of
export function peek(o) { return o.secret; }
