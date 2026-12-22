// Encoding and decoding of hex-encoded binary, e.g. `0x23` -> `#`.
package encoding_hex

import "base:intrinsics"
import "base:runtime"
import "core:io"
import "core:simd"
import "core:strings"

/*
	Copyright 2023 Laytan Laats.
	Copyright 2026 Jeroen van Rijn <nom@duclavier.com>.
	Made available under Odin's license.

	List of contributors:
		Laytan Laats:    Initial implementation.
		Jeroen van Rijn: `encode_upper`, `encode_upper_into_writer`, documentation.
		mo:              `decode_into_buffer`.
		bplu4t2f:        Error handling.
*/

/*
Encodes a byte slice into a lowercase hex sequence

*Allocates Using Provided Allocator*

Inputs:
- src: The `[]byte` to be hex-encoded
- allocator: (default: context.allocator)
- loc: The caller location for debugging purposes (default: #caller_location)

Returns:
- res: The hex-encoded result
- err: An optional allocator error if one occurred, `.None` otherwise
*/
encode :: proc(src: []byte, allocator := context.allocator, loc := #caller_location) -> (res: []byte, err: runtime.Allocator_Error) #optional_allocator_error {
	return encode_alloc(src, "0123456789abcdef", allocator, loc)
}

/*
Encodes a byte slice as a lowercase hex sequence into an `io.Writer`

Inputs:
- dst: The `io.Writer` to encode into
- src: The `[]byte` to be hex-encoded

Returns:
- err: An `io.Error` if one occurred, `.None` otherwise
*/
encode_into_writer :: proc(dst: io.Writer, src: []byte) -> (err: io.Error) {
	return encode_into_writer_table(dst, src, "0123456789abcdef")
}

/*
Encodes a byte slice into an uppercase hex sequence

*Allocates Using Provided Allocator*

Inputs:
- src: The `[]byte` to be hex-encoded
- allocator: (default: context.allocator)
- loc: The caller location for debugging purposes (default: #caller_location)

Returns:
- res: The hex-encoded result
- err: An optional allocator error if one occurred, `.None` otherwise
*/
encode_upper :: proc(src: []byte, allocator := context.allocator, loc := #caller_location) -> (res: []byte, err: runtime.Allocator_Error) #optional_allocator_error {
	return encode_alloc(src, "0123456789ABCDEF", allocator, loc)
}

/*
Encodes a byte slice as an uppercase hex sequence into an `io.Writer`

Inputs:
- dst: The `io.Writer` to encode into
- src: The `[]byte` to be hex-encoded

Returns:
- err: An `io.Error` if one occurred, `.None` otherwise
*/
encode_upper_into_writer :: proc(dst: io.Writer, src: []byte) -> (err: io.Error) {
	return encode_into_writer_table(dst, src, "0123456789ABCDEF")
}

/*
Decodes a hex sequence into a byte slice

*Allocates Using Provided Allocator*

Inputs:
- src: The `[]byte` to be hex-decoded
- allocator: (default: context.allocator)
- loc: The caller location for debugging purposes (default: #caller_location)

Returns:
- dst: The hex sequence decoded into bytes, `nil` on failure
- err: `.Invalid_Length` if `len(src)` is odd, else an allocator error if one occurred, else
  `.Invalid_Character` if `src` holds a byte that isn't a hex digit, `nil` otherwise
*/
decode :: proc(src: []byte, allocator := context.allocator, loc := #caller_location) -> (dst: []byte, err: Error) {
	if len(src) % 2 == 1 {
		return nil, .Invalid_Length
	}

	dst = runtime.mem_alloc_non_zeroed(len(src) / 2, 1, allocator, loc) or_return

	if !decode_bytes(dst, src) {
		delete(dst, allocator, loc)
		return nil, .Invalid_Character
	}

	return dst, nil
}

/*
Decodes a hex sequence into a byte slice

Inputs:
- src: The `[]byte` to be hex-decoded
- buf: A buffer large enough to hold the decoded sequence, or `src` itself to decode in place

Returns:
- dst: `buf[:len(src) / 2]` holding the decoded bytes, `nil` on failure
- ok:  `false` if `len(src)` is odd, if `buf` is shorter than `len(src) / 2`, or if `src`
  holds a byte that isn't a hex digit, `true` otherwise. In the last case `buf` already
  holds the bytes decoded from the pairs before the bad one.
*/
decode_into_buffer :: proc(src: []byte, buf: []byte) -> (dst: []byte, ok: bool) #optional_ok {
	dst_len := len(src) / 2
	if len(src) % 2 == 1 || len(buf) < dst_len || !decode_bytes(buf[:dst_len], src) {
		return
	}
	return buf[:dst_len], true
}

/*
Decodes two hex digits, optionally prefixed with `0x` or `0X`, to a byte

Inputs:
- str: A hex-encoded `string`, e.g. `"0x23"`

Returns:
- res: The decoded byte, e.g. `'#'`
- ok:  `false` if `str` isn't two hex digits after the optional prefix, `true` otherwise
*/
decode_sequence :: proc(str: string) -> (res: byte, ok: bool) {
	str := str
	if strings.has_prefix(str, "0x") || strings.has_prefix(str, "0X") {
		str = str[2:]
	}

	if len(str) != 2 {
		return 0, false
	}

	upper := hex_digit(str[0]) or_return
	lower := hex_digit(str[1]) or_return

	return upper << 4 | lower, true
}

@(private, rodata)
HEX_NIBBLE := [256]u8 {
	0..<'0' = 0xff, ':'..<'A' = 0xff, 'G'..<'a' = 0xff, 'g'..=0xff = 0xff,
	'0' = 0, '1' = 1, '2' = 2, '3' = 3, '4' = 4,
	'5' = 5, '6' = 6, '7' = 7, '8' = 8, '9' = 9,
	'a' = 10, 'b' = 11, 'c' = 12, 'd' = 13, 'e' = 14, 'f' = 15,
	'A' = 10, 'B' = 11, 'C' = 12, 'D' = 13, 'E' = 14, 'F' = 15,
}

@(private)
encode_alloc :: proc(src: []byte, $TABLE: string, allocator := context.allocator, loc := #caller_location) -> (res: []byte, err: runtime.Allocator_Error) {
	if len(src) > max(int) / 2 {
		return nil, .Out_Of_Memory
	}
	res = runtime.mem_alloc_non_zeroed(len(src) * 2, 1, allocator, loc) or_return
	encode_bytes(res, src, TABLE)
	return
}

@(private)
encode_bytes :: proc(dst, src: []byte, $TABLE: string) #no_bounds_check {
	i, j := 0, 0
	when simd.HAS_HARDWARE_SIMD {
		ALPHA_OFF :: u8(TABLE[10] - '0' - 10)
		sp := raw_data(src)
		dp := raw_data(dst)
		for ; i + 8 <= len(src); i += 8 {
			raw := intrinsics.unaligned_load(cast(^u64)sp[i:])
			v := transmute(simd.u8x16)[2]u64{raw, 0}
			hi := simd.shr(v, 4)
			lo := v & 0x0f
			nibbles := simd.shuffle(hi, lo, 0, 16, 1, 17, 2, 18, 3, 19, 4, 20, 5, 21, 6, 22, 7, 23)
			alpha := simd.lanes_gt(nibbles, simd.u8x16(9)) & simd.u8x16(ALPHA_OFF)
			out := nibbles + simd.u8x16('0') + alpha
			intrinsics.unaligned_store(cast(^simd.u8x16)dp[j:], out)
			j += 16
		}
	}
	table := TABLE
	for ; i < len(src); i += 1 {
		v := src[i]
		dst[j]   = table[v>>4]
		dst[j+1] = table[v&0x0f]
		j += 2
	}
}

@(private)
decode_bytes :: proc(dst, src: []byte) -> bool #no_bounds_check {
	i, j := 0, 0
	when simd.HAS_HARDWARE_SIMD {
		sp := raw_data(src)
		dp := raw_data(dst)
		for ; j + 16 <= len(src); j += 16 {
			v := intrinsics.unaligned_load(cast(^simd.u8x16)sp[j:])
			is_digit := simd.lanes_le(v - simd.u8x16('0'), simd.u8x16(9))
			lower := v | simd.u8x16(0x20)
			is_alpha := simd.lanes_le(lower - simd.u8x16('a'), simd.u8x16(5))
			valid := is_digit | is_alpha
			when ODIN_ARCH == .arm64 || ODIN_ARCH == .arm32 {
				if simd.reduce_min(valid) == 0 {
					break
				}
			} else {
				if transmute(u16)simd.extract_msbs(valid) != 0xffff {
					break
				}
			}
			nib := (v & simd.u8x16(0x0f)) + simd.shr(v, 6) * simd.u8x16(9)
			hi := simd.shuffle(nib, nib, 0, 2, 4, 6, 8, 10, 12, 14)
			lo := simd.shuffle(nib, nib, 1, 3, 5, 7, 9, 11, 13, 15)
			packed := simd.shl(hi, 4) | lo
			intrinsics.unaligned_store(cast(^#simd[8]u8)dp[i:], packed)
			i += 8
		}
	}
	for ; j + 2 <= len(src); j += 2 {
		a := HEX_NIBBLE[src[j]]
		b := HEX_NIBBLE[src[j+1]]
		if (a | b) & 0xf0 != 0 {
			return false
		}
		dst[i] = (a << 4) | b
		i += 1
	}
	return true
}

@(private)
encode_into_writer_table :: proc(dst: io.Writer, src: []byte, $TABLE: string) -> (err: io.Error) {
	buf: [256]byte = ---
	for i := 0; i < len(src); {
		chunk := min(len(src) - i, len(buf) / 2)
		encode_bytes(buf[:chunk*2], src[i:i+chunk], TABLE)
		io.write_full(dst, buf[:chunk*2]) or_return
		i += chunk
	}
	return
}

@(private)
hex_digit :: proc(char: byte) -> (u8, bool) #no_bounds_check {
	d := HEX_NIBBLE[char]
	return d & 0x0f, d != 0xff
}
