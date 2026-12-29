import hxmc.Platform;
import hxmc.unsafe.*;

// Explicit NativeGc.collect(true) releases both the old from-space and the
// grown empty nursery back to the OS (phys_footprint on macOS, RSS on Linux),
// and subsequent allocations see clean zeroed nursery pages.
@:hxmc.c extern class Usage {
	static function getpid():Int;
	static function proc_pid_rusage(pid:Int, flavor:Int, buffer:Ptr):Int;
}

class Holder {
	public var a:Int;
	public var b:String;
	public var data:haxe.io.Bytes;

	public function new(sz:Int) {
		if (sz > 0) {
			data = haxe.io.Bytes.alloc(sz);
			data.set(0, 1);
			data.set(sz - 1, 2);
		}
	}
}

class GcReleaseNursery {
	static var keep:Array<Holder>;
	static var garbage:Array<Holder>;

	static function main() {
		// what the process holds besides the heap: under --mir-run, the
		// compiler's code and its collector's threads
		hxmc.NativeGc.collect(true);
		var base = used() - hxmc.GcStats.liveBytes();
		fill();
		var before = used();
		garbage = null;
		hxmc.NativeGc.collect(true);
		var after = used();
		var live = hxmc.GcStats.liveBytes();
		var measured = before >= 0 && after >= 0;
		var dropped = !measured || before - after > 100.0 * 1048576;
		var slack = Platform.os() == Platform.MACOS ? 10.0 * 1048576 : 24.0 * 1048576;
		var tight = !measured || after - live - base < slack;
		Sys.println("dropped: " + dropped);
		Sys.println("tight: " + tight);
		if (measured && (!dropped || !tight))
			Sys.println("before=" + Std.int(before / 1048576) + " MB after=" + Std.int(after / 1048576) + " MB live=" + Std.int(live / 1048576) + " MB base=" + Std.int(base / 1048576) + " MB");
		// Verify fresh nursery pages are zero-initialized on reuse
		var zeroOk = true;
		for (i in 0...1000) {
			var h = new Holder(0);
			if (h.a != 0 || h.b != null || h.data != null) zeroOk = false;
		}
		Sys.println("zeroed: " + zeroOk);
		if (keep.length == 0) Sys.println("unreachable");
	}

	static function fill() {
		keep = [];
		for (i in 0...200)
			keep.push(new Holder(100000)); // ~20 MB live
		garbage = [];
		for (i in 0...1500)
			garbage.push(new Holder(100000)); // ~150 MB garbage
	}

	@:hxmc.unsafe(gc) static function used():Float {
		if (Platform.os() == Platform.MACOS) {
			var buf = IoBuffer.alloc(256);
			var ok = Usage.proc_pid_rusage(Usage.getpid(), 2, buf.ptr) == 0;
			var f:Float = ok ? cast Mem.getI64(buf.ptr, 72) : -1;
			buf.free();
			return f;
		}
		if (Platform.os() == Platform.LINUX) {
			var statm = sys.io.File.getContent("/proc/self/statm").split(" ");
			return Std.parseFloat(statm[1]) * 4096;
		}
		return -1;
	}
}
