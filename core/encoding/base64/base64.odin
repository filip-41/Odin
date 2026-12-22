/*
`Base64` encoding and decoding.

A secondary param can be used to supply a custom alphabet to `encode` and a matching decoding table to `decode`.

If none is supplied it just uses the standard Base64 alphabet.

By default `encode` emits padding. Encode options can omit it: with
`{.No_Padding}` the output is the canonical unpadded ("raw") form of
RFC 4648 section 3.2, and `encoded_len` reports the shorter length.

By default `decode` is lenient: it accepts padded and unpadded input and any
number of trailing padding characters (`"QQ====="` decodes to `A`), and it
doesn't check the trailing padding bits. Decode options can enable strict
(RFC 4648 section 3.5) canonical decoding: `{.Strict}` requires correct
padding and zero trailing bits, while `{.Strict, .No_Padding}` accepts only
canonical unpadded input, and `{.Strict, .Optional_Padding}` accepts either
(as Matrix's "Unpadded Base64" asks of decoders).
*/
package encoding_base64

import "base:intrinsics"
import "base:runtime"
import "core:bytes"
import "core:io"

@(rodata)
ENC_TABLE := [64]byte {
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H',
    'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P',
    'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X',
    'Y', 'Z', 'a', 'b', 'c', 'd', 'e', 'f',
    'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n',
    'o', 'p', 'q', 'r', 's', 't', 'u', 'v',
    'w', 'x', 'y', 'z', '0', '1', '2', '3',
    '4', '5', '6', '7', '8', '9', '+', '/',
}

// Encoding table for Base64url variant
@(rodata)
ENC_URL_TABLE := [64]byte {
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H',
    'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P',
    'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X',
    'Y', 'Z', 'a', 'b', 'c', 'd', 'e', 'f',
    'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n',
    'o', 'p', 'q', 'r', 's', 't', 'u', 'v',
    'w', 'x', 'y', 'z', '0', '1', '2', '3',
    '4', '5', '6', '7', '8', '9', '-', '_',
}

PADDING :: '='

@(rodata)
DEC_TABLE := [256]i8 {
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, 62, -1, -1, -1, 63,
    52, 53, 54, 55, 56, 57, 58, 59,
    60, 61, -1, -1, -1, -1, -1, -1,
    -1,  0,  1,  2,  3,  4,  5,  6,
     7,  8,  9, 10, 11, 12, 13, 14,
    15, 16, 17, 18, 19, 20, 21, 22,
    23, 24, 25, -1, -1, -1, -1, -1,
    -1, 26, 27, 28, 29, 30, 31, 32,
    33, 34, 35, 36, 37, 38, 39, 40,
    41, 42, 43, 44, 45, 46, 47, 48,
    49, 50, 51, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
}

// Decoding table for Base64url variant
@(rodata)
DEC_URL_TABLE := [256]i8 {
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, 62, -1, -1,
    52, 53, 54, 55, 56, 57, 58, 59,
    60, 61, -1, -1, -1, -1, -1, -1,
    -1,  0,  1,  2,  3,  4,  5,  6,
     7,  8,  9, 10, 11, 12, 13, 14,
    15, 16, 17, 18, 19, 20, 21, 22,
    23, 24, 25, -1, -1, -1, -1, 63,
    -1, 26, 27, 28, 29, 30, 31, 32,
    33, 34, 35, 36, 37, 38, 39, 40,
    41, 42, 43, 44, 45, 46, 47, 48,
    49, 50, 51, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
    -1, -1, -1, -1, -1, -1, -1, -1,
}

Error :: union #shared_nil {
	runtime.Allocator_Error,
	io.Error,
	Decode_Error,
}

Decode_Error :: enum {
	None,
	Invalid_Character,
	Invalid_Padding,
	Non_Canonical,
	Malformed_Quantum,
}

// Decode_Option selects optional validation performed by the decode routines.
Decode_Option :: enum {
	// Strict requires canonical input as described in RFC 4648 section 3.5:
	// trailing padding bits must be zero, padding must be exact, and padding
	// characters may only appear at the end.
	Strict,
	// No_Padding rejects the padding character, requiring unpadded input.
	No_Padding,
	// Optional_Padding accepts unpadded input as well as padded input. With
	// Strict, padding that is present must still be exact ("Zg" and "Zg=="
	// are accepted, "Zg=" is not). No_Padding takes precedence.
	Optional_Padding,
}

// Decode_Options is a set of Decode_Option values.
Decode_Options :: bit_set[Decode_Option; u8]

// Encode_Option selects optional behavior of the encode routines.
Encode_Option :: enum {
	// No_Padding omits the padding character from the output (RFC 4648
	// section 3.2), producing the canonical unpadded ("raw") form.
	// Combine with ENC_URL_TABLE for unpadded base64url, as used by JOSE.
	No_Padding,
}

// Encode_Options is a set of Encode_Option values.
Encode_Options :: bit_set[Encode_Option; u8]

encode :: proc(data: []byte, ENC_TBL := ENC_TABLE, allocator := context.allocator, options := Encode_Options{}) -> (encoded: string, err: runtime.Allocator_Error) #optional_allocator_error {
	out_length := encoded_len(data, options)
	if out_length == 0 {
		return
	}

	out := runtime.mem_alloc_non_zeroed(out_length, 1, allocator) or_return
	encode_impl(out, data, ENC_TBL, options)

	encoded = transmute(string)(out)

	return
}

encode_into_buf :: proc(dst, data: []byte, ENC_TBL := ENC_TABLE, options := Encode_Options{}) -> (encoded: []byte, err: Error) {
	out_length := encoded_len(data, options)
	if out_length == 0 {
		return
	}
	if len(dst) < out_length {
		return nil, io.Error.Short_Buffer
	}

	encode_impl(dst[:out_length], data, ENC_TBL, options)
	return dst[:out_length], nil
}

encode_into :: proc(w: io.Writer, data: []byte, ENC_TBL := ENC_TABLE, options := Encode_Options{}) -> io.Error {
	buf: [1024]byte
	for rest := data; len(rest) > 0; {
		n := min(len(rest), len(buf) / 4 * 3)
		encoded, _ := encode_into_buf(buf[:], rest[:n], ENC_TBL, options)
		io.write_full(w, encoded) or_return
		rest = rest[n:]
	}
	return nil
}

@(private)
encode_impl :: proc(dst, data: []byte, #by_ptr enc_tbl: [64]byte, options: Encode_Options) #no_bounds_check {
	length := len(data)
	i, o := 0, 0
	for ; i + 3 <= length; i += 3 {
		block := (uint(data[i]) << 16) | (uint(data[i+1]) << 8) | uint(data[i+2])
		dst[o+0] = enc_tbl[(block >> 18) & 63]
		dst[o+1] = enc_tbl[(block >> 12) & 63]
		dst[o+2] = enc_tbl[(block >> 6) & 63]
		dst[o+3] = enc_tbl[block & 63]
		o += 4
	}
	rem := length - i
	if rem > 0 {
		c0 := uint(data[i])
		c1 := uint(data[i+1]) if rem == 2 else 0
		block := (c0 << 16) | (c1 << 8)
		dst[o+0] = enc_tbl[(block >> 18) & 63]
		dst[o+1] = enc_tbl[(block >> 12) & 63]
		if rem == 2 {
			dst[o+2] = enc_tbl[(block >> 6) & 63]
			if .No_Padding not_in options {
				dst[o+3] = PADDING
			}
		} else if .No_Padding not_in options {
			dst[o+2] = PADDING
			dst[o+3] = PADDING
		}
	}
}

encoded_len :: proc(data: []byte, options := Encode_Options{}) -> int {
	length := len(data)
	if length > max(int) / 4 * 3 {
		return max(int)
	}

	n := length / 3 * 4
	switch length % 3 {
	case 1: n += 2 if .No_Padding in options else 4
	case 2: n += 3 if .No_Padding in options else 4
	}
	return n
}

@(private)
Decode_Info :: struct {
	out_length: int,
	trimmed_in: string,
}

@(private)
decode_analyze :: proc(data: string, #by_ptr dec_tbl: [256]i8, options: Decode_Options) -> (info: Decode_Info, err: Decode_Error) {
	n := len(data)
	if n == 0 {
		return
	}

	si := n
	pad := 0
	if .No_Padding in options {
		if bytes.index_byte(transmute([]u8)data, PADDING) >= 0 {
			return {}, .Invalid_Padding
		}
	} else {
		for si > 0 && data[si - 1] == PADDING {
			si -= 1
			pad += 1
		}
		if options != {} && bytes.index_byte(transmute([]u8)data[:si], PADDING) >= 0 {
			// Interior padding, e.g. QQ=Q
			return {}, .Invalid_Padding
		}
	}

	rem := si & 3
	if rem == 1 {
		return {}, .Malformed_Quantum
	}

	if .Strict in options {
		if .No_Padding not_in options && !(.Optional_Padding in options && pad == 0) {
			if n % 4 != 0 || pad != (4 - rem) & 3 {
				return {}, .Invalid_Padding
			}
		}
		if rem != 0 {
			c := dec_tbl[data[si - 1]]
			if c < 0 {
				return {}, .Invalid_Character
			}
			if c & (0x0f if rem == 2 else 0x03) != 0 {
				return {}, .Non_Canonical
			}
		}
	}

	info = {
		out_length = (si >> 2) * 3 + max(rem - 1, 0),
		trimmed_in = data[:si],
	}
	return
}

decode :: proc(data: string, DEC_TBL := DEC_TABLE, allocator := context.allocator, options := Decode_Options{}) -> (decoded: []byte, err: Error) {
	decode_info := decode_analyze(data, DEC_TBL, options) or_return

	if decode_info.out_length == 0 {
		return nil, nil
	}

	buf: []byte
	if buf, err = runtime.mem_alloc_non_zeroed(decode_info.out_length, 1, allocator); err != nil {
		return
	}

	decoded, err = decode_impl(buf, decode_info.trimmed_in, DEC_TBL)
	if err != nil {
		delete(buf, allocator)
	}

	return
}

decode_into_buf :: proc(dst: []byte, data: string, DEC_TBL := DEC_TABLE, options := Decode_Options{}) -> (decoded: []byte, err: Error) {
	decode_info := decode_analyze(data, DEC_TBL, options) or_return

	if decode_info.out_length == 0 {
		return
	}
	if len(dst) < decode_info.out_length {
		return nil, io.Error.Short_Buffer
	}

	return decode_impl(dst, decode_info.trimmed_in, DEC_TBL)
}

decode_into :: proc(w: io.Writer, data: string, DEC_TBL := DEC_TABLE, options := Decode_Options{}) -> Error {
	decode_info := decode_analyze(data, DEC_TBL, options) or_return

	buf: [1024]byte
	for rest := decode_info.trimmed_in; len(rest) > 0; {
		n := min(len(rest), len(buf) / 3 * 4)
		decoded := decode_impl(buf[:], rest[:n], DEC_TBL) or_return
		io.write_full(w, decoded) or_return
		rest = rest[n:]
	}
	return nil
}

@(private)
decode_chunk_error :: proc(chunk: string, #by_ptr dec_tbl: [256]i8) -> Decode_Error {
	for i in 0..<len(chunk) {
		c := chunk[i]
		if c != PADDING && dec_tbl[c] & ~i8(0x3f) != 0 {
			return .Invalid_Character
		}
	}
	return .Invalid_Padding
}

@(private)
decode_impl :: proc(dst: []byte, data: string, #by_ptr DEC_TBL: [256]i8) -> ([]byte, Decode_Error) {
	dst_cursor: int

	// Note: decode_analyze handles removing padding.

	c0, c1, c2, c3: int
	d0, d1, d2, d3: i8
	b0, b1, b2: int
	i: int
	for ; i + 4 <= len(data); i += 4 {
		#no_bounds_check {
			d0 = DEC_TBL[data[i]]
			d1 = DEC_TBL[data[i + 1]]
			d2 = DEC_TBL[data[i + 2]]
			d3 = DEC_TBL[data[i + 3]]

			if intrinsics.unlikely((d0 | d1 | d2 | d3) & ~i8(0x3f) != 0) {
				return nil, decode_chunk_error(data[i:i + 4], DEC_TBL)
			}

			c0, c1, c2, c3 = int(d0), int(d1), int(d2), int(d3)

			b0 = (c0 << 2) | (c1 >> 4)
			b1 = (c1 << 4) | (c2 >> 2)
			b2 = (c2 << 6) | c3

			dst[dst_cursor+0] = byte(b0)
			dst[dst_cursor+1] = byte(b1)
			dst[dst_cursor+2] = byte(b2)
			dst_cursor += 3
		}
	}

	rest_in := len(data) - i
	if rest_in > 0 {
		#no_bounds_check {
			d0 = DEC_TBL[data[i + 0]]
			d1 = DEC_TBL[data[i + 1]]
			d2 = DEC_TBL[data[i + 2]] if rest_in >= 3 else 0

			if intrinsics.unlikely((d0 | d1 | d2) & ~i8(0x3f) != 0) {
				return nil, decode_chunk_error(data[i:], DEC_TBL)
			}

			c0, c1, c2 = int(d0), int(d1), int(d2)

			dst[dst_cursor] = byte((c0 << 2) | (c1 >> 4))
			if rest_in == 3 {
				dst[dst_cursor + 1] = byte((c1 << 4) | (c2 >> 2))
			}
			dst_cursor += rest_in - 1
		}
	}

	return dst[:dst_cursor], nil
}

// The length `decode` returns for `data` with the same table and options.
// Not every character is checked, so it can succeed where `decode` fails:
// "!!!!" gives 3.
decoded_len :: proc(data: string, DEC_TBL := DEC_TABLE, options: Decode_Options = {}) -> (n: int, err: Decode_Error) {
	info := decode_analyze(data, DEC_TBL, options) or_return
	n = info.out_length
	return
}
