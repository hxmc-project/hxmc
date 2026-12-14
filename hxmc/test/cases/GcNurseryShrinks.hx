import haxe.io.Bytes;
import sys.thread.Thread;

// An object the nursery has room for when its allocation starts, and no
// longer once it collected: the nursery is sized by the threads that allocate
// (16 MB each at most) and shrinks some collections after they ended. The
// allocation then goes to the old space (Gc.allocNow; it collected for room
// in the nursery forever). In a child process, for the nursery to adapt: the
// corpus runs with a fixed one (RT_MINOR_KB).
class GcNurseryShrinks {
	static inline var THREADS = 8;
	static var kept:Array<Bytes> = [];

	static function grow() {
		var done = new sys.thread.Lock();
		for (_ in 0...THREADS)
			Thread.create(() -> {
				var live:Array<Bytes> = [];
				for (i in 0...400)
					live[i & 15] = Bytes.alloc(256 << 10);
				done.release();
			});
		for (_ in 0...THREADS)
			done.wait();
	}

	static function main() {
		if (Sys.args()[0] != "child") {
			Sys.putEnv("RT_MINOR_KB", null);
			var p = new sys.io.Process(Sys.programPath(), ["child"]);
			Sys.print(p.stdout.readAll().toString());
			Sys.println("exit " + p.exitCode());
			p.close();
			return;
		}
		var total = 0.0;
		for (round in 0...4) {
			grow();
			// (2 MB live of each 22: enough promoted for the nursery not to shrink
			// for that first)
			for (i in 0...160) {
				kept[i & 7] = Bytes.alloc(2 << 20);
				total += Bytes.alloc(20 << 20).length;
			}
		}
		Sys.println("allocated " + total / (1 << 20) + " MB");
	}
}
