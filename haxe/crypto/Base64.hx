/*
 * Copyright (C)2005-2019 Haxe Foundation
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 */

package haxe.crypto;

/**
	Allows one to encode/decode String and bytes using Base64 encoding.
**/
#if (cpp && !cppia && !macro)
@:cppFileCode('#include <hx/FastHash.h>')
#end
class Base64 {
	public static var CHARS(default, null) = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	public static var BYTES(default, null) = haxe.io.Bytes.ofString(CHARS);

	public static var URL_CHARS(default, null) = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
	public static var URL_BYTES(default, null) = haxe.io.Bytes.ofString(URL_CHARS);

	public static function encode(bytes:haxe.io.Bytes, complement = true):String {
		#if (cpp && !cppia && !macro)
		if (bytes.length < 0x10000000)
			return nativeEncode(bytes, CHARS, complement);
		#end
		var str = new BaseCode(BYTES).encodeBytes(bytes).toString();
		if (complement)
			switch (bytes.length % 3) {
				case 1:
					str += "==";
				case 2:
					str += "=";
				default:
			}
		return str;
	}

	public static function decode(str:String, complement = true):haxe.io.Bytes {
		#if (cpp && !cppia && !macro)
		var decoded = nativeDecode(str, CHARS, complement);
		if (decoded != null)
			return decoded;
		#end
		if (complement)
			while (str.charCodeAt(str.length - 1) == "=".code)
				str = str.substr(0, -1);
		return new BaseCode(BYTES).decodeBytes(haxe.io.Bytes.ofString(str));
	}

	public static function urlEncode(bytes:haxe.io.Bytes, complement = false):String {
		#if (cpp && !cppia && !macro)
		if (bytes.length < 0x10000000)
			return nativeEncode(bytes, URL_CHARS, complement);
		#end
		var str = new BaseCode(URL_BYTES).encodeBytes(bytes).toString();
		if (complement)
			switch (bytes.length % 3) {
				case 1:
					str += "==";
				case 2:
					str += "=";
				default:
			}
		return str;
	}

	public static function urlDecode(str:String, complement = false):haxe.io.Bytes {
		#if (cpp && !cppia && !macro)
		var decoded = nativeDecode(str, URL_CHARS, complement);
		if (decoded != null)
			return decoded;
		#end
		if (complement)
			while (str.charCodeAt(str.length - 1) == "=".code)
				str = str.substr(0, -1);
		return new BaseCode(URL_BYTES).decodeBytes(haxe.io.Bytes.ofString(str));
	}

	#if (cpp && !cppia && !macro)
	@:unreflective static function nativeEncode(bytes:haxe.io.Bytes, chars:String, complement:Bool):String {
		var length = bytes.length;
		var size = Std.int((length * 8 + 5) / 6);
		var total = complement ? Std.int((length + 2) / 3) * 4 : size;
		if (total == 0)
			return "";
		var data = bytes.getData();
		untyped __cpp__('char *text = ::hx::NewString({0})', total);
		untyped __cpp__('hxh_base64_encode((const unsigned char *){0}->getBase(), (size_t){1}, {2}.raw_ptr(), text); for (int i = {3}; i < {4}; i++) text[i] = 61', data, length, chars, size, total);
		return untyped __cpp__('::String(text, {0})', total);
	}

	@:unreflective static function nativeDecode(str:String, chars:String, complement:Bool):haxe.io.Bytes {
		if (str == null || !untyped __cpp__('{0}.isAsciiEncoded()', str) || str.length >= 0x10000000)
			return null;
		var length = str.length;
		if (complement)
			while (length > 0 && StringTools.unsafeCodeAt(str, length - 1) == "=".code)
				length--;
		var out = haxe.io.Bytes.alloc((length * 6) >> 3);
		if (out.length == 0)
			return length == 0 ? out : null;
		var target = out.getData();
		return untyped __cpp__('hxh_base64_decode({0}.raw_ptr(), (size_t){1}, {2}.raw_ptr(), (unsigned char *){3}->getBase())', str, length, chars, target) ? out : null;
	}
	#end
}
