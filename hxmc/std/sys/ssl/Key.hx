// hxmc: Eval's std/eval/_std/sys/ssl/Key.hx as of upstream d3d74a9 (upstream
// replaced it with eval.ssl in 03afba72e) over hxmc.NativeSsl (hxmc.rt.Ssl);
// readPEM passes its password on, as upstream's new one (the old one dropped it)

package sys.ssl;

import haxe.io.Bytes;
import hxmc.NativeSsl;

@:coreApi
class Key {
	var native:Dynamic;

	function new() {
		native = NativeSsl.pkInit();
	}

	static public function loadFile(file:String, ?isPublic:Bool, ?pass:String):Key {
		var key = new Key();
		var code = if (isPublic) {
			NativeSsl.pkParsePublicKeyfile(key.native, file);
		} else {
			NativeSsl.pkParseKeyfile(key.native, file, pass, Mbedtls.getDefaultCtrDrbg());
		}
		if (code != 0) {
			throw(NativeSsl.strerror(code));
		}
		return key;
	}

	static function parse(data:Bytes, isPublic:Bool, ?pass:String):Key {
		var key = new Key();
		var code = if (isPublic) {
			NativeSsl.pkParsePublicKey(key.native, data);
		} else {
			NativeSsl.pkParseKey(key.native, data, pass, Mbedtls.getDefaultCtrDrbg());
		}
		if (code != 0) {
			throw(NativeSsl.strerror(code));
		}
		return key;
	}

	static public function readPEM(data:String, isPublic:Bool, ?pass:String):Key {
		return parse(Bytes.ofString(data), isPublic, pass);
	}

	static public function readDER(data:haxe.io.Bytes, isPublic:Bool):Key {
		return parse(data, isPublic);
	}
}
