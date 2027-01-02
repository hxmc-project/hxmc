// hxmc: std/sys/ssl/Digest.hx over hxmc.NativeSsl (hxmc.rt.Ssl), as the port's
// Eval (haxe/src/libs/haxe_ssl_mbedtls/HaxeSsl.hx, class Digest); errors are
// thrown as mbedtls's messages, as Key's

package sys.ssl;

import haxe.io.Bytes;
import hxmc.NativeSsl;

@:coreApi
class Digest {
	// mbedtls_md_type_t
	static function mdType(alg:DigestAlgorithm):Int {
		return switch alg {
			case MD5: 3;
			case SHA1: 4;
			case SHA224: 5;
			case SHA256: 6;
			case SHA384: 7;
			case SHA512: 8;
			case RIPEMD160: 9;
		}
	}

	public static function make(data:Bytes, alg:DigestAlgorithm):Bytes {
		var h = NativeSsl.md(mdType(alg), data);
		if (h == null)
			throw "Unsupported hash algorithm";
		return h;
	}

	public static function sign(data:Bytes, privKey:Key, alg:DigestAlgorithm):Bytes {
		var sig = Bytes.alloc(NativeSsl.PK_SIGNATURE_MAX_SIZE);
		var r = NativeSsl.pkSign(@:privateAccess privKey.native, mdType(alg), make(data, alg), sig, Mbedtls.getDefaultCtrDrbg());
		if (r < 0)
			throw NativeSsl.strerror(r);
		return sig.sub(0, r);
	}

	public static function verify(data:Bytes, signature:Bytes, pubKey:Key, alg:DigestAlgorithm):Bool {
		return NativeSsl.pkVerify(@:privateAccess pubKey.native, mdType(alg), make(data, alg), signature) == 0;
	}
}
