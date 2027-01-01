package libs.haxe_ssl_mbedtls;

import haxe.io.Bytes;
#if (target.name == "hxmc")
import hxmc.NativeSsl;
#end

// port: libs/haxe_ssl/haxe_ssl.mli, the TLS of Eval's natives
// (macros/eval/EvalSsl.hx). Upstream links one of two implementations:
// OpenSSL (libs/haxe_ssl_openssl, the default, which the reference is built
// with) or mbedtls (libs/haxe_ssl_mbedtls/haxe_ssl.ml). hxmc bundles mbedtls
// (hxmc/deps), so this is the mbedtls one, over hxmc.NativeSsl
// (hxmc/std/hxmc/rt/Ssl.hx). Where Eval's std (std/eval/_std/sys/ssl/Socket.hx)
// or a macro's results depend on it, it does what the OpenSSL one does:
// - Digest is implemented (upstream's mbedtls one raises "unimplemented"), with
//   mbedtls's md and pk: the same digests and PKCS#1 v1.5 signatures;
// - handshake raises Verify_error when the peer's certificate fails
//   verification, with mbedtls's reasons as the message;
// - read and write return -1 when the call would block and -2 once the peer
//   closed the session (mbedtls's codes otherwise reach the std as Eof), and
//   raise Error on any other failure.
// Error messages are mbedtls's (mbedtls_strerror of mbedtls's own codes), not
// OpenSSL's. A failed send/recv of the socket raises Error with its Unix error
// (hxmc.rt.Ssl's BIO, see `checkBio`). On hosts other than hxmc every function
// raises Error.
class Error extends haxe.Exception {
	public final msg:String;

	public function new(msg:String) {
		super(msg);
		this.msg = msg;
	}
}

class VerifyError extends haxe.Exception {
	public final msg:String;

	public function new(msg:String) {
		super(msg);
		this.msg = msg;
	}
}

private class Native {
	public static function handleError(r:Int):Void {
		#if (target.name == "hxmc")
		if (r < 0) throw new Error(NativeSsl.strerror(r));
		#end
	}

	public static function notSupported():Dynamic {
		throw new Error("TLS (haxe_ssl) is not supported by haxe-in-haxe on this host");
	}
}

class Rng {
	static var rng_:Null<Dynamic> = null;

	// port: upstream seeds it when the module is initialized
	public static function rng():Dynamic {
		#if (target.name == "hxmc")
		if (rng_ == null) {
			var rng = NativeSsl.ctrDrbgInit();
			var entropy = NativeSsl.entropyInit();
			NativeSsl.ctrDrbgSeed(rng, entropy);
			rng_ = rng;
		}
		return rng_;
		#else
		return Native.notSupported();
		#end
	}
}

class Certificate {
	public static function fromFile(file:String):Dynamic {
		#if (target.name == "hxmc")
		var crt = NativeSsl.x509CrtInit();
		Native.handleError(NativeSsl.x509CrtParseFile(crt, file));
		return crt;
		#else
		return Native.notSupported();
		#end
	}

	public static function fromPath(path:String):Dynamic {
		#if (target.name == "hxmc")
		var crt = NativeSsl.x509CrtInit();
		Native.handleError(NativeSsl.x509CrtParsePath(crt, path));
		return crt;
		#else
		return Native.notSupported();
		#end
	}

	public static function fromString(data:String):Dynamic {
		#if (target.name == "hxmc")
		var crt = NativeSsl.x509CrtInit();
		Native.handleError(NativeSsl.x509CrtParse(crt, Bytes.ofString(data)));
		return crt;
		#else
		return Native.notSupported();
		#end
	}

	public static function loadDefaults():Dynamic {
		#if (target.name == "hxmc")
		var crt = NativeSsl.x509CrtInit();
		if (NativeSsl.certLoadDefaults(crt) != 0) {
			var certPaths = [
				"/etc/ssl/certs/ca-certificates.crt", /* Debian/Ubuntu/Gentoo etc. */
				"/etc/pki/tls/certs/ca-bundle.crt", /* Fedora/RHEL */
				"/etc/ssl/ca-bundle.pem", /* OpenSUSE */
				"/etc/pki/tls/cacert.pem", /* OpenELEC */
				"/etc/ssl/certs", /* SLES10/SLES11 */
				"/system/etc/security/cacerts", /* Android */
				"/usr/local/share/certs/ca-root-nss.crt", /* FreeBSD/DragonFly */
				"/etc/ssl/cert.pem", /* OpenBSD */
				"/etc/openssl/certs/ca-certificates.crt", /* NetBSD */
			];
			for (path in certPaths) {
				if (sys.FileSystem.exists(path)) {
					if (sys.FileSystem.isDirectory(path))
						Native.handleError(NativeSsl.x509CrtParsePath(crt, path))
					else
						Native.handleError(NativeSsl.x509CrtParseFile(crt, path));
				}
			}
		}
		return crt;
		#else
		return Native.notSupported();
		#end
	}

	public static function getAltNames(crt:Dynamic):Array<String> {
		#if (target.name == "hxmc")
		return NativeSsl.certAltNames(crt);
		#else
		return Native.notSupported();
		#end
	}

	public static function getNotBefore(crt:Dynamic):Float {
		#if (target.name == "hxmc")
		return NativeSsl.certNotBefore(crt);
		#else
		return Native.notSupported();
		#end
	}

	public static function getNotAfter(crt:Dynamic):Float {
		#if (target.name == "hxmc")
		return NativeSsl.certNotAfter(crt);
		#else
		return Native.notSupported();
		#end
	}

	public static function getIssuer(crt:Dynamic, name:String):Null<String> {
		#if (target.name == "hxmc")
		return NativeSsl.certIssuer(crt, name);
		#else
		return Native.notSupported();
		#end
	}

	public static function getSubject(crt:Dynamic, name:String):Null<String> {
		#if (target.name == "hxmc")
		return NativeSsl.certSubject(crt, name);
		#else
		return Native.notSupported();
		#end
	}

	// port: null: None
	public static function next(crt:Dynamic):Null<Dynamic> {
		#if (target.name == "hxmc")
		return NativeSsl.x509Next(crt);
		#else
		return Native.notSupported();
		#end
	}

	public static function addPem(crt:Dynamic, pem:String):Void {
		#if (target.name == "hxmc")
		Native.handleError(NativeSsl.x509CrtParse(crt, Bytes.ofString(pem)));
		#else
		Native.notSupported();
		#end
	}

	public static function addDer(crt:Dynamic, der:Bytes):Void {
		#if (target.name == "hxmc")
		Native.handleError(NativeSsl.x509CrtParse(crt, der));
		#else
		Native.notSupported();
		#end
	}
}

class Key {
	public static function loadFile(file:String, isPublic:Null<Bool>, pass:Null<String>):Dynamic {
		#if (target.name == "hxmc")
		var key = NativeSsl.pkInit();
		if (isPublic != null && isPublic)
			Native.handleError(NativeSsl.pkParsePublicKeyfile(key, file))
		else
			Native.handleError(NativeSsl.pkParseKeyfile(key, file, pass, Rng.rng()));
		return key;
		#else
		return Native.notSupported();
		#end
	}

	static function parse(data:Bytes, isPublic:Bool, pass:Null<String>):Dynamic {
		#if (target.name == "hxmc")
		var key = NativeSsl.pkInit();
		if (isPublic)
			Native.handleError(NativeSsl.pkParsePublicKey(key, data))
		else
			Native.handleError(NativeSsl.pkParseKey(key, data, pass, Rng.rng()));
		return key;
		#else
		return Native.notSupported();
		#end
	}

	public static function readPem(data:String, isPublic:Bool, pass:Null<String>):Dynamic {
		return parse(Bytes.ofString(data), isPublic, pass);
	}

	public static function readDer(data:Bytes, isPublic:Bool):Dynamic {
		return parse(data, isPublic, null);
	}
}

enum DigestAlgorithm {
	MD5;
	SHA1;
	SHA224;
	SHA256;
	SHA384;
	SHA512;
	RIPEMD160;
}

// port: upstream's mbedtls implementation raises "unimplemented"; this is
// mbedtls's md and pk, as the OpenSSL implementation's EVP digests and signatures
class Digest {
	// port: mbedtls_md_type_t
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

	static function hash(data:Bytes, alg:DigestAlgorithm):Bytes {
		#if (target.name == "hxmc")
		var h = NativeSsl.md(mdType(alg), data);
		if (h == null) throw new Error("Unsupported hash algorithm");
		return h;
		#else
		return Native.notSupported();
		#end
	}

	public static function make(data:Bytes, alg:DigestAlgorithm):Bytes {
		return hash(data, alg);
	}

	public static function sign(data:Bytes, key:Dynamic, alg:DigestAlgorithm):Bytes {
		#if (target.name == "hxmc")
		var sig = Bytes.alloc(NativeSsl.PK_SIGNATURE_MAX_SIZE);
		var r = NativeSsl.pkSign(key, mdType(alg), hash(data, alg), sig, Rng.rng());
		Native.handleError(r);
		return sig.sub(0, r);
		#else
		return Native.notSupported();
		#end
	}

	public static function verify(data:Bytes, signature:Bytes, key:Dynamic, alg:DigestAlgorithm):Bool {
		#if (target.name == "hxmc")
		return NativeSsl.pkVerify(key, mdType(alg), hash(data, alg), signature) == 0;
		#else
		return Native.notSupported();
		#end
	}
}

enum VerifyMode {
	None;
	Optional;
	Required;
}

class Config {
	public static function create(isServer:Bool):Dynamic {
		#if (target.name == "hxmc")
		var conf = NativeSsl.configInit();
		Native.handleError(NativeSsl.configDefaults(conf, if (isServer) 1 else 0, 0, 0));
		NativeSsl.confRng(conf, Rng.rng());
		return conf;
		#else
		return Native.notSupported();
		#end
	}

	public static function setVerifyMode(conf:Dynamic, verifyMode:VerifyMode):Void {
		#if (target.name == "hxmc")
		NativeSsl.confAuthmode(conf, switch verifyMode {
			case None: 0;
			case Optional: 1;
			case Required: 2;
		});
		#else
		Native.notSupported();
		#end
	}

	public static function setCaChain(conf:Dynamic, crt:Dynamic):Void {
		#if (target.name == "hxmc")
		NativeSsl.confCaChain(conf, crt);
		#else
		Native.notSupported();
		#end
	}
}

class Connection {
	// port: mbedtls's codes (mbedtls/ssl.h, x509.h)
	static inline var ERR_SSL_WANT_READ = -0x6900;
	static inline var ERR_SSL_WANT_WRITE = -0x6880;
	static inline var ERR_SSL_PEER_CLOSE_NOTIFY = -0x7880;
	static inline var ERR_X509_CERT_VERIFY_FAILED = -0x2700;

	public static function create(conf:Dynamic):Dynamic {
		#if (target.name == "hxmc")
		var ctx = NativeSsl.sslInit();
		Native.handleError(NativeSsl.sslSetup(ctx, conf));
		return ctx;
		#else
		return Native.notSupported();
		#end
	}

	// port: the BIO is the socket's descriptor (hxmc.rt.Ssl, "Deviation"):
	// set_bio with Unix.send/Unix.recv is set_socket
	public static final supportsSetSocket = true;

	public static function setSocket(conn:Dynamic, socket:Int):Void {
		#if (target.name == "hxmc")
		NativeSsl.sslSetBio(conn, socket);
		#else
		Native.notSupported();
		#end
	}

	#if (target.name == "hxmc")
	// port: the Unix error of a failed send/recv of the BIO, as OCaml's
	// Unix_error would print it, raised as an Error (upstream lets the
	// Unix_error escape through mbedtls; Eval reports both the same way)
	static function checkBio(conn:Dynamic, r:Int):Int {
		var err = NativeSsl.bioError(conn);
		if (err != 0)
			throw new Error(hxmc.NativeNet.strerror(err) + "(" + (NativeSsl.bioErrorSend(conn) ? "send" : "recv") + ", )");
		return r;
	}
	#end

	public static function handshake(conn:Dynamic):Bool {
		#if (target.name == "hxmc")
		var r = checkBio(conn, NativeSsl.sslHandshake(conn));
		if (r == 0) return true;
		if (r == ERR_SSL_WANT_READ || r == ERR_SSL_WANT_WRITE) return false;
		if (r == ERR_X509_CERT_VERIFY_FAILED) throw new VerifyError(StringTools.trim(NativeSsl.sslVerifyInfo(conn)));
		throw new Error(NativeSsl.strerror(r));
		#else
		return Native.notSupported();
		#end
	}

	#if (target.name == "hxmc")
	// port: the OpenSSL implementation's results (see the module comment)
	static function result(r:Int):Int {
		if (r >= 0) return r;
		if (r == ERR_SSL_WANT_READ || r == ERR_SSL_WANT_WRITE) return -1;
		if (r == ERR_SSL_PEER_CLOSE_NOTIFY) return -2;
		throw new Error(NativeSsl.strerror(r));
	}
	#end

	public static function read(conn:Dynamic, buf:Bytes, pos:Int, len:Int):Int {
		#if (target.name == "hxmc")
		return result(checkBio(conn, NativeSsl.sslRead(conn, buf, pos, len)));
		#else
		return Native.notSupported();
		#end
	}

	public static function write(conn:Dynamic, buf:Bytes, pos:Int, len:Int):Int {
		#if (target.name == "hxmc")
		return result(checkBio(conn, NativeSsl.sslWrite(conn, buf, pos, len)));
		#else
		return Native.notSupported();
		#end
	}

	// port: null: None
	public static function getPeerCertificate(conn:Dynamic):Null<Dynamic> {
		#if (target.name == "hxmc")
		return NativeSsl.sslGetPeerCert(conn);
		#else
		return Native.notSupported();
		#end
	}

	public static function setHostname(conn:Dynamic, name:String):Void {
		#if (target.name == "hxmc")
		Native.handleError(NativeSsl.sslSetHostname(conn, name));
		#else
		Native.notSupported();
		#end
	}
}
