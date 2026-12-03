extends RefCounted
## The small part of the OpenStreetMap PBF format that the importer needs.
## Format: https://wiki.openstreetmap.org/wiki/PBF_Format
## A file is a list of blocks: header length, BlobHeader, then a Blob that is
## usually zlib compressed. All messages use Protocol Buffers encoding.

const MAX_HEADER_BYTES := 65536
const MAX_BLOCK_BYTES := 33554432


## Walks through one Protocol Buffers message. "ok" turns false on bad data.
class Cursor:
	var data: PackedByteArray
	var pos := 0
	var ok := true

	func _init(bytes: PackedByteArray) -> void:
		data = bytes

	func more() -> bool:
		return ok and pos < data.size()

	func varint() -> int:
		var value := 0
		var shift := 0
		while pos < data.size() and shift < 64:
			var piece: int = data[pos]
			pos += 1
			value |= (piece & 127) << shift
			if piece < 128:
				return value
			shift += 7
		ok = false
		return 0

	## A length followed by that many bytes (strings, messages, packed lists).
	func chunk() -> PackedByteArray:
		var length := varint()
		if not ok or length < 0 or length > data.size() - pos:
			ok = false
			return PackedByteArray()
		var part := data.slice(pos, pos + length)
		pos += length
		return part

	## Passes over a field that is not needed.
	func skip(wire_type: int) -> void:
		match wire_type:
			0:
				varint()
			1:
				pos += 8
			2:
				chunk()
			5:
				pos += 4
			_:
				ok = false
		if pos > data.size():
			ok = false


## Signed numbers stored as "sint64" use zigzag encoding. (GDScript cannot
## shift negative numbers, but real map values never need it.)
static func zigzag(value: int) -> int:
	return (value >> 1) ^ -(value & 1)


## A packed list of unsigned numbers.
static func unsigned_list(bytes: PackedByteArray) -> PackedInt64Array:
	var values := PackedInt64Array()
	var cursor := Cursor.new(bytes)
	while cursor.more():
		values.append(cursor.varint())
	return values


## A packed list of signed numbers, each stored as the change from the last.
## Written as one loop because it runs hundreds of millions of times on import.
static func delta_list(bytes: PackedByteArray) -> PackedInt64Array:
	var values := PackedInt64Array()
	values.resize(bytes.size())  # There is at most one number per byte.
	var count := 0
	var total := 0
	var value := 0
	var shift := 0
	for piece in bytes:
		value |= (piece & 127) << shift
		if piece < 128:
			total += (value >> 1) ^ -(value & 1)
			values[count] = total
			count += 1
			value = 0
			shift = 0
		else:
			shift += 7
	values.resize(count)
	return values


## Reads the next block of the file.
## Returns { "type": String, "data": PackedByteArray, "error": String },
## or an empty Dictionary at the end of the file.
static func next_block(file: FileAccess) -> Dictionary:
	if file.get_position() >= file.get_length():
		return {}
	var size_bytes := file.get_buffer(4)
	if size_bytes.size() < 4:
		return _broken("The file ends early. Download it again.")
	var header_size: int = (size_bytes[0] << 24) | (size_bytes[1] << 16) \
		| (size_bytes[2] << 8) | size_bytes[3]
	if header_size <= 0 or header_size > MAX_HEADER_BYTES:
		return _broken("This is not an OpenStreetMap .osm.pbf file.")
	var header := file.get_buffer(header_size)
	if header.size() < header_size:
		return _broken("The file ends early. Download it again.")

	var type := ""
	var blob_size := -1
	var cursor := Cursor.new(header)
	while cursor.more():
		var key := cursor.varint()
		if key == 10:  # Field 1, text.
			type = cursor.chunk().get_string_from_utf8()
		elif key == 24:  # Field 3, number.
			blob_size = cursor.varint()
		else:
			cursor.skip(key & 7)
	if not cursor.ok or type == "" or blob_size < 0 or blob_size > MAX_BLOCK_BYTES + MAX_HEADER_BYTES:
		return _broken("This is not an OpenStreetMap .osm.pbf file.")
	var blob := file.get_buffer(blob_size)
	if blob.size() < blob_size:
		return _broken("The file ends early. Download it again.")

	var raw := PackedByteArray()
	var packed := PackedByteArray()
	var raw_size := 0
	cursor = Cursor.new(blob)
	while cursor.more():
		var key := cursor.varint()
		if key == 10:  # Field 1: stored without compression.
			raw = cursor.chunk()
		elif key == 16:  # Field 2: size after decompression.
			raw_size = cursor.varint()
		elif key == 26:  # Field 3: zlib compressed.
			packed = cursor.chunk()
		else:
			cursor.skip(key & 7)
	if not cursor.ok:
		return _broken("A block in the file is damaged.")
	if not packed.is_empty():
		if raw_size <= 0 or raw_size > MAX_BLOCK_BYTES:
			return _broken("A block in the file is damaged.")
		raw = packed.decompress(raw_size, FileAccess.COMPRESSION_DEFLATE)
		if raw.size() != raw_size:
			return _broken("A block in the file could not be decompressed.")
	elif raw.is_empty():
		return _broken("The file uses a compression method that is not supported.")
	return {"type": type, "data": raw, "error": ""}


static func _broken(message: String) -> Dictionary:
	return {"type": "", "data": PackedByteArray(), "error": message}
