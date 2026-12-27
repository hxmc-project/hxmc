// an ES module of Fields.hx's: code that constructs a class it is given and calls a method by name, as React does
export function mount(cls) { return new cls().mounted(); }
