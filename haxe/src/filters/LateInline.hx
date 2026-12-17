package filters;

import core.Ast;
import core.TType;
import core.TFunctions as TypeOps;
import core.Define;
import core.MetaList.StrictMeta as MetaTag;
import core.ds.VectorTools.vector;
import context.SafeCom;
import context.Typecore;
import optimization.Inline;
import optimization.Optimizer;
import haxe.ds.Vector;

using core.ds.VectorTools;

// port: hxmc's -D hxmc.late-inline, not in upstream (docs/hxmc.md, "Late
// ... inlining"; upstream's plan: HaxeFoundation/haxe#8942). The typer
// ... leaves calls to inline functions as calls (Calls.makeCall), and this
// ... pass inlines them as the first step of the filters, before
// ... handle_abstract_casts (Filters.runSafeFilters). By then every
// ... @:generic instance has its concrete types.
// ...
// ... The typer still checks each call. It still inlines in a var
// ... initializer (Calls.typingVarInit) and calls to a local inline function
// ... (Calls.localInlineFunction). A call-site `inline f()` of a function not
// ... declared inline is marked with @:inline (markForced).
// ...
// ... The body inlined is the callee's cfExprUnoptimized, which Filters.run
// ... saves before any filter runs, with its own calls inlined first
// ... (expandFunc). The callee's cfExpr may be halfway through its own
// ... filters on another thread, and inlining it would make the output
// ... depend on timing (HaxeFoundation/haxe#13239). A function is not inlined
// ... into its own body: that call stays a call, as upstream, where the
// ... typer cannot inline a function that is still being typed.
class LateInline {
	// port: (not in the macro context: it runs no filters before Eval runs its code)
	public static inline function enabled(defines:DefineContext, isMacroContext:Bool):Bool
		return !isMacroContext && Define.rawDefined(defines, "hxmc.late_inline");

	// port: run once the calls are inlined, on every type, before the other filters: hxmc
	// ... checks there what it checks after typing without late inlining (hxmc.TargetFlags)
	public static var afterHook:Null<(com:context.Common.CommonContext, types:Array<ModuleType>) -> Void> = null;

	public static function markForced(call:TExpr):TExpr
		return TypeOps.mk(TMeta({meta: MetaTag.Inline, exprs: vector(), pos: core.Globals.nullPos}, call), call.etype, call.epos);

	public static function run(scom:SafeContext, e:TExpr):TExpr
		return new LateInline(scom, [scom.curfield]).loop(e);

	// port: the body of cf with its own calls inlined: what the typer would have inlined
	public static function expand(scom:SafeContext, cf:TClassField, fd:TFunc):TFunc
		return new LateInline(scom, []).expandFunc(cf, fd);

	// port: the expanded bodies, by the expression they were made from (Filters.run clears it)
	static var expanded = new haxe.ds.ObjectMap<TExpr, TFunc>();
	static final expandedMutex = new sys.thread.Mutex();

	public static function clear():Void {
		expandedMutex.acquire();
		expanded = new haxe.ds.ObjectMap();
		expandedMutex.release();
	}

	final scom:SafeContext;
	// port: the functions being inlined or expanded, outermost first
	final stack:Array<TClassField>;
	// port: how many calls were left because their function is on the stack
	var cuts = 0;

	function new(scom:SafeContext, stack:Array<TClassField>) {
		this.scom = scom;
		this.stack = stack;
	}

	function loop(e:TExpr):TExpr {
		return switch e.eexpr {
			case TMeta({meta: MetaTag.Inline}, call = {eexpr: TCall(_, _)}):
				inlineCall(call, true);
			case TCall(_, _):
				inlineCall(e, false);
			case _:
				core.Texpr.mapExpr(loop, e);
		};
	}

	// port: A callee's body is expanded before it is inlined, as the typer inlined
	// ... the calls in it when it typed it. This matters for what the inliner sees:
	// ... an abstract method that calls another one changing `this` changes `this`
	// ... itself once that call is inlined, and is then inlined writing to the
	// ... caller's value rather than to a copy (Int64's postIncrement).
	function expandFunc(cf:TClassField, fd:TFunc):TFunc {
		var src = fd.tfExpr;
		expandedMutex.acquire();
		var done = expanded.get(src);
		expandedMutex.release();
		if (done != null) return done;
		var cuts = this.cuts;
		stack.push(cf);
		var e = loop(src);
		stack.pop();
		var r:TFunc = e == src ? fd : {tfArgs: fd.tfArgs, tfType: fd.tfType, tfExpr: e};
		// port: (a body with a call cut short depends on the stack: not kept)
		if (this.cuts == cuts) {
			expandedMutex.acquire();
			expanded.set(src, r);
			expandedMutex.release();
		}
		return r;
	}

	function inlineCall(call:TExpr, forced:Bool):TExpr {
		var e = core.Texpr.mapExpr(loop, call);
		switch e.eexpr {
			case TCall(ef = {eexpr: TField(ethis, fa)}, el):
				var c:Null<TClass>, cf:TClassField;
				switch fa {
					case FInstance(c1, _, cf1) | FStatic(c1, cf1):
						c = c1;
						cf = cf1;
					case FAnon(cf1):
						c = null;
						cf = cf1;
					case _:
						return e;
				}
				if (!(forced || SafeCom.needsInline(scom, c, cf))) return e;
				if (stack.contains(cf)) {
					cuts++;
					return e;
				}
				var fd = switch cf.cfExprUnoptimized == null ? cf.cfExpr : cf.cfExprUnoptimized {
					case {eexpr: TFunction(fd)}: expandFunc(cf, fd);
					case _: return e;
				};
				var config = Inline.inlineConfig(c, cf, el, e.etype);
				var reduced = el.map(e -> Optimizer.reduceExpression(scom, e));
				// port: the signature the typer unified the arguments with (an abstract's method leaves out `this`)
				var callArgs = switch TypeOps.follow(ef.etype) {
					case TFun(sig) if (sig.args.length <= el.length):
						var skip = el.length - sig.args.length;
						Vector.fromArrayCopy([for (i in 0...el.length) i < skip ? el[i].etype : sig.args[i - skip].type]);
					case _: null;
				};
				return Inline.typeInline(Inline.contextOfScom(scom), cf, fd, ethis, reduced, e.etype, config, e.epos,
					Typecore.isForcedInline(c, cf), false, callArgs);
			case _:
				return e;
		}
	}
}
