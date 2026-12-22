package encoding_csv

import "core:io"
import "core:strings"
import "core:unicode/utf8"

// Writer is a data structure used for writing records using a CSV-encoding.
Writer :: struct {
	// Field delimiter (set to ',' with writer_init)
	comma: rune,

	// if set to true, \r\n will be used as the line terminator
	use_crlf: bool,

	w: io.Writer,
}

// writer_init initializes a Writer that writes to w
writer_init :: proc(writer: ^Writer, w: io.Writer) {
	switch writer.comma {
	case '\x00', '\n', '\r', 0xfffd:
		writer.comma = ','
	}
	writer.w = w
}

// write writes a single CSV record to w with any necessary quoting.
// A record is a slice of strings, where each string is a single field.
// A record of one empty field is written as "" so that it reads back.
//
// If the underlying io.Writer requires flushing, make sure to call io.flush
write :: proc(w: ^Writer, record: []string) -> io.Error #no_bounds_check {
	CHAR_SET :: "\n\r\""

	field_needs_quoting :: proc(w: ^Writer, field: string) -> bool #no_bounds_check {
		switch {
		case field == "": // No need to quote empty strings
			return false
		case field == `\.`: // Postgres is weird
			return true
		case w.comma < utf8.RUNE_SELF: // ASCII optimization
			delim := byte(w.comma)
			for i in 0..<len(field) {
				switch field[i] {
				case '\n', '\r', '"', delim:
					return true
				}
			}
		case:
			if strings.contains_rune(field, w.comma) {
				return true
			}
			if strings.contains_any(field, CHAR_SET) {
				return true
			}
		}

		// Leading spaces need quoting
		c := field[0]
		if c < utf8.RUNE_SELF {
			return c == ' ' || (c >= '\t' && c <= '\r')
		}
		r, _ := utf8.decode_rune_in_string(field)
		return strings.is_space(r)
	}

	if !is_valid_delim(w.comma) {
		return .No_Progress // TODO(bill): Is this a good error?
	}

	put :: #force_inline proc(dst: io.Writer, buf: []byte, n: ^int, s: string) -> io.Error {
		if len(s) == 0 { return nil }
		if n^ + len(s) > len(buf) {
			if n^ > 0 {
				io.write_full(dst, buf[:n^]) or_return
				n^ = 0
			}
			if len(s) > len(buf) {
				_, err := io.write_string(dst, s)
				return err
			}
		}
		copy(buf[n^:], s)
		n^ += len(s)
		return nil
	}

	buf: [1024]byte = ---
	n := 0
	comma_bytes, comma_len := utf8.encode_rune(w.comma)
	comma_str := string(comma_bytes[:comma_len])

	lone_empty := len(record) == 1 && record[0] == ""

	for _, field_idx in record {
		field := record[field_idx]

		if field_idx > 0 {
			put(w.w, buf[:], &n, comma_str) or_return
		}

		if !lone_empty && !field_needs_quoting(w, field) {
			put(w.w, buf[:], &n, field) or_return
			continue
		}

		put(w.w, buf[:], &n, `"`) or_return

		for len(field) > 0 {
			i := strings.index_any(field, CHAR_SET)
			if i < 0 {
				i = len(field)
			}

			put(w.w, buf[:], &n, field[:i]) or_return
			field = field[i:]

			if len(field) > 0 {
				switch field[0] {
				case '\r':
					if !w.use_crlf || !strings.has_prefix(field[1:], "\n") {
						put(w.w, buf[:], &n, "\r") or_return
					}
				case '\n':
					put(w.w, buf[:], &n, "\r\n" if w.use_crlf else "\n") or_return
				case '"':
					put(w.w, buf[:], &n, `""`) or_return
				}
				field = field[1:]
			}
		}
		put(w.w, buf[:], &n, `"`) or_return
	}

	put(w.w, buf[:], &n, "\r\n" if w.use_crlf else "\n") or_return
	_, err := io.write_full(w.w, buf[:n])
	return err
}

// write_all writes multiple CSV records to w using write, and then flushes (if necessary).
write_all :: proc(w: ^Writer, records: [][]string) -> io.Error {
	for record in records {
		write(w, record) or_return
	}
	return writer_flush(w)
}

// writer_flush flushes the underlying io.Writer.
// If the underlying io.Writer does not support flush, nil is returned.
writer_flush :: proc(w: ^Writer) -> io.Error {
	err := io.flush(auto_cast w.w)
	return nil if err == .Unsupported else err
}
