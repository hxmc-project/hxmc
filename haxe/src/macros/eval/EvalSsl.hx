package macros.eval;

import macros.eval.EvalValue;
import macros.eval.EvalContext;
import macros.eval.EvalHash;
import macros.eval.EvalEncode;
import macros.eval.EvalDecode;
import macros.eval.EvalExceptions;
import libs.haxe_ssl_mbedtls.HaxeSsl;

using macros.eval.EvalValue.EvalValueTools;

// port: Haxe_ssl is libs/haxe_ssl_mbedtls/HaxeSsl.hx (mbedtls, which hxmc
// bundles; the reference links the OpenSSL implementation): see there for what
// differs. Field lists are `{name, value}` pairs; `init_fields` is passed as a
// function.
class EvalSsl {
	static function asCert(vthis:Value):Dynamic {
		return switch vthis {
			case VInstance({ikind: ISslCertificate(i)}): i;
			case _: EvalExceptions.unexpectedValue(vthis, "sys.ssl.Certificate");
		}
	}

	static function encodeCert(crt:Dynamic):Value {
		return EvalEncode.encodeInstance(EvalHash.key_sys_ssl_Certificate, ISslCertificate(crt));
	}

	static function decodeDigestAlgorithm(alg:Value):DigestAlgorithm {
		return switch EvalDecode.decodeString(alg) {
			case "MD5": DigestAlgorithm.MD5;
			case "SHA1": DigestAlgorithm.SHA1;
			case "SHA224": DigestAlgorithm.SHA224;
			case "SHA256": DigestAlgorithm.SHA256;
			case "SHA384": DigestAlgorithm.SHA384;
			case "SHA512": DigestAlgorithm.SHA512;
			case "RIPEMD160": DigestAlgorithm.RIPEMD160;
			case _: EvalExceptions.unexpectedValue(alg, "sys.ssl.DigestAlgorithm");
		}
	}

	static function asKey(vthis:Value):Dynamic {
		return switch vthis {
			case VInstance({ikind: ISslKey(i)}): i;
			case _: EvalExceptions.unexpectedValue(vthis, "sys.ssl.Key");
		}
	}

	static function encodeKey(key:Dynamic):Value {
		return EvalEncode.encodeInstance(EvalHash.key_sys_ssl_Key, ISslKey(key));
	}

	static function asConnection(vthis:Value):Dynamic {
		return switch vthis {
			case VInstance({ikind: ISslConnection(i)}): i;
			case _: EvalExceptions.unexpectedValue(vthis, "eval.ssl.Ssl");
		}
	}

	static function encodeConnection(conn:Dynamic):Value {
		return EvalEncode.encodeInstance(EvalHash.key_eval_ssl_Ssl, ISslConnection(conn));
	}

	static function decodeVerifyMode(v:Value):VerifyMode {
		return switch EvalDecode.decodeInt(v) {
			case 0: VerifyMode.Required;
			case 1: VerifyMode.Optional;
			case 2: VerifyMode.None;
			case _: EvalExceptions.unexpectedValue(v, "eval.ssl.Config.VerifyMode");
		}
	}

	static function asConfig(vthis:Value):Dynamic {
		return switch vthis {
			case VInstance({ikind: ISslConfig(i)}): i;
			case _: EvalExceptions.unexpectedValue(vthis, "eval.ssl.Config");
		}
	}

	static function encodeConfig(conf:Dynamic):Value {
		return EvalEncode.encodeInstance(EvalHash.key_eval_ssl_Config, ISslConfig(conf));
	}

	// port: the descriptor of the socket (the BIO of HaxeSsl.Connection, see there)
	static function asSocket(vthis:Value):Int {
		return switch vthis {
			case VInstance({ikind: ISocket(sock)}): sock.closed ? -1 : sock.fd;
			case _: EvalExceptions.unexpectedValue(vthis, "NativeSocket");
		}
	}

	static function raiseSsl(s:String):Dynamic {
		return EvalContext.excString(s);
	}

	public static function initConstructors(add:(Int, Array<Value>->Value) -> Void):Void {
		add(EvalHash.key_eval_ssl_Config, args -> switch args {
			case [isServer]: encodeConfig(Config.create(EvalDecode.decodeBool(isServer)));
			case _: core.Globals.die("", "evalSsl.ml");
		});
		add(EvalHash.key_eval_ssl_Ssl, args -> switch args {
			case [conf]: encodeConnection(Connection.create(asConfig(conf)));
			case _: core.Globals.die("", "evalSsl.ml");
		});
	}

	public static function initFields(initFields:(GlobalTypePathArg, Array<{name:String, value:Value}>,
		Array<{name:String, value:Value}>) -> Void):Void {
		function nativeCert(self:Value):Dynamic {
			return asCert(self);
		}
		initFields({pack: ["sys", "ssl"], name: "Certificate"}, [
			{
				name: "loadFile",
				value: EvalEncode.vfun1(file -> encodeCert(try Certificate.fromFile(core.Vfs.resolve(EvalDecode.decodeString(file))) catch (e:Error)
					raiseSsl(e.msg)))
			},
			{
				name: "loadPath",
				value: EvalEncode.vfun1(path -> encodeCert(try Certificate.fromPath(core.Vfs.resolve(EvalDecode.decodeString(path))) catch (e:Error)
					raiseSsl(e.msg)))
			},
			{
				name: "fromString",
				value: EvalEncode.vfun1(str -> encodeCert(try Certificate.fromString(EvalDecode.decodeString(str)) catch (e:Error) raiseSsl(e.msg)))
			},
			{
				name: "loadDefaults",
				value: EvalEncode.vfun0(() -> encodeCert(try Certificate.loadDefaults() catch (e:Error) raiseSsl(e.msg)))
			},
		], [
			{
				name: "get_commonName",
				value: EvalEncode.vifun0(self -> {
					var x509Crt = nativeCert(self);
					switch Certificate.getSubject(x509Crt, "CN") {
						case null: VNull;
						case s: EvalEncode.encodeString(s);
					}
				})
			},
			{
				name: "get_altNames",
				value: EvalEncode.vifun0(self -> {
					var x509Crt = nativeCert(self);
					var a = Certificate.getAltNames(x509Crt);
					VArray(EvalArray.ofList(a.map(EvalEncode.encodeString)));
				})
			},
			{
				name: "get_notAfter",
				value: EvalEncode.vifun0(self -> {
					var x509Crt = nativeCert(self);
					var f = Certificate.getNotAfter(x509Crt);
					EvalEncode.encodeInstance(EvalHash.key_Date, IDate(f));
				})
			},
			{
				name: "get_notBefore",
				value: EvalEncode.vifun0(self -> {
					var x509Crt = nativeCert(self);
					var f = Certificate.getNotBefore(x509Crt);
					EvalEncode.encodeInstance(EvalHash.key_Date, IDate(f));
				})
			},
			{
				name: "issuer",
				value: EvalEncode.vifun1((self, field) -> {
					var x509Crt = nativeCert(self);
					switch Certificate.getIssuer(x509Crt, EvalDecode.decodeString(field)) {
						case null: VNull;
						case s: EvalEncode.encodeString(s);
					}
				})
			},
			{
				name: "subject",
				value: EvalEncode.vifun1((self, field) -> {
					var x509Crt = nativeCert(self);
					switch Certificate.getSubject(x509Crt, EvalDecode.decodeString(field)) {
						case null: VNull;
						case s: EvalEncode.encodeString(s);
					}
				})
			},
			{
				name: "next",
				value: EvalEncode.vifun0(self -> {
					var crt = nativeCert(self);
					switch Certificate.next(crt) {
						case null: VNull;
						case crt: EvalEncode.encodeInstance(EvalHash.key_sys_ssl_Certificate, ISslCertificate(crt));
					}
				})
			},
			{
				name: "add",
				value: EvalEncode.vifun1((self, pem) -> {
					var crt = nativeCert(self);
					try Certificate.addPem(crt, EvalDecode.decodeString(pem)) catch (e:Error) raiseSsl(e.msg);
					VNull;
				})
			},
			{
				name: "addDER",
				value: EvalEncode.vifun1((self, der) -> {
					var crt = nativeCert(self);
					try Certificate.addDer(crt, EvalDecode.decodeBytes(der)) catch (e:Error) raiseSsl(e.msg);
					VNull;
				})
			},
		]);
		initFields({pack: ["sys", "ssl"], name: "Digest"}, [
			{
				name: "make",
				value: EvalEncode.vfun2((data, alg) -> {
					var data = EvalDecode.decodeBytes(data);
					var alg = decodeDigestAlgorithm(alg);
					EvalEncode.encodeBytes(try Digest.make(data, alg) catch (e:Error) raiseSsl(e.msg));
				})
			},
			{
				name: "sign",
				value: EvalEncode.vfun3((data, privKey, alg) -> {
					var data = EvalDecode.decodeBytes(data);
					var privKey = asKey(privKey);
					var alg = decodeDigestAlgorithm(alg);
					EvalEncode.encodeBytes(try Digest.sign(data, privKey, alg) catch (e:Error) raiseSsl(e.msg));
				})
			},
			{
				name: "verify",
				value: EvalEncode.vfun4((data, signature, key, alg) -> {
					var data = EvalDecode.decodeBytes(data);
					var signature = EvalDecode.decodeBytes(signature);
					var key = asKey(key);
					var alg = decodeDigestAlgorithm(alg);
					EvalValueTools.vbool(try Digest.verify(data, signature, key, alg) catch (e:Error) raiseSsl(e.msg));
				})
			},
		], []);
		initFields({pack: ["sys", "ssl"], name: "Key"}, [
			{
				name: "loadFile",
				value: EvalEncode.vfun3((file, isPublic, pass) -> {
					var file = core.Vfs.resolve(EvalDecode.decodeString(file));
					var isPublic = EvalDecode.decodeOptional(EvalDecode.decodeBool, isPublic);
					var pass = EvalDecode.decodeOptional(EvalDecode.decodeString, pass);
					encodeKey(try Key.loadFile(file, isPublic, pass) catch (e:Error) raiseSsl(e.msg));
				})
			},
			{
				name: "readPEM",
				value: EvalEncode.vfun3((data, isPublic, pass) -> {
					var file = EvalDecode.decodeString(data);
					var isPublic = EvalDecode.decodeBool(isPublic);
					var pass = EvalDecode.decodeOptional(EvalDecode.decodeString, pass);
					encodeKey(try Key.readPem(file, isPublic, pass) catch (e:Error) raiseSsl(e.msg));
				})
			},
			{
				name: "readDER",
				value: EvalEncode.vfun2((data, isPublic) -> {
					var data = EvalDecode.decodeBytes(data);
					var isPublic = EvalDecode.decodeBool(isPublic);
					encodeKey(try Key.readDer(data, isPublic) catch (e:Error) raiseSsl(e.msg));
				})
			},
		], []);
		initFields({pack: ["eval", "ssl"], name: "Config"}, [], [
			{
				name: "setVerifyMode",
				value: EvalEncode.vifun1((vthis, mode) -> {
					var conf = asConfig(vthis);
					var mode = decodeVerifyMode(mode);
					Config.setVerifyMode(conf, mode);
					VNull;
				})
			},
			{
				name: "setCa",
				value: EvalEncode.vifun1((vthis, ca) -> {
					var conf = asConfig(vthis);
					var ca = asCert(ca);
					Config.setCaChain(conf, ca);
					VNull;
				})
			},
		]);
		initFields({pack: ["eval", "ssl"], name: "Ssl"}, [], [
			{
				name: "handshake",
				value: EvalEncode.vifun0(vthis -> {
					var conn = asConnection(vthis);
					EvalValueTools.vbool(try {
						Connection.handshake(conn);
					} catch (e:Error) {
						raiseSsl(e.msg);
					} catch (e:VerifyError) {
						EvalContext.excString("Certificate verification failed: " + e.msg);
					});
				})
			},
			{
				name: "setSocket",
				value: EvalEncode.vifun1((vthis, socket) -> {
					var conn = asConnection(vthis);
					var socket = asSocket(socket);
					// port: always (see HaxeSsl.Connection.setSocket)
					if (Connection.supportsSetSocket) Connection.setSocket(conn, socket);
					VNull;
				})
			},
			{
				name: "setHostname",
				value: EvalEncode.vifun1((vthis, name) -> {
					var conn = asConnection(vthis);
					var name = EvalDecode.decodeString(name);
					Connection.setHostname(conn, name);
					VNull;
				})
			},
			{
				name: "getPeerCertificate",
				value: EvalEncode.vifun0(vthis -> {
					var conn = asConnection(vthis);
					EvalEncode.encodeNullable(encodeCert, Connection.getPeerCertificate(conn));
				})
			},
			{
				name: "read",
				value: EvalEncode.vifun3((vthis, buf, pos, len) -> {
					var conn = asConnection(vthis);
					var buf = EvalDecode.decodeBytes(buf);
					var pos = EvalDecode.decodeInt(pos);
					var len = EvalDecode.decodeInt(len);
					EvalValueTools.vint(try Connection.read(conn, buf, pos, len) catch (e:Error) raiseSsl(e.msg));
				})
			},
			{
				name: "write",
				value: EvalEncode.vifun3((vthis, buf, pos, len) -> {
					var conn = asConnection(vthis);
					var buf = EvalDecode.decodeBytes(buf);
					var pos = EvalDecode.decodeInt(pos);
					var len = EvalDecode.decodeInt(len);
					EvalValueTools.vint(try Connection.write(conn, buf, pos, len) catch (e:Error) raiseSsl(e.msg));
				})
			},
		]);
	}
}

typedef GlobalTypePathArg = {pack:Array<String>, name:String};
