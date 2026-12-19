extends Node
class_name FEAGIBitVisualization
## Neural activity from a feagi-core server, which streams one bit per voxel for the whole brain.
## The bits are pushed to the GPU as one texture ([member texture]) shared by every cortical area's
## material, and each area's shader reads its own range of it, starting at the byte index the
## server's visualization context gives for it.
##
## The texture is shared as a resource every material references, not as a global shader uniform,
## as global samplers read nothing in the Compatibility renderer.
##
## The server increments a change counter whenever the connectome's structure changes (a cortical
## area added, removed or resized), which moves where each area's bits start. When a packet's
## counter differs from the one the context was fetched for, the context is fetched again, one
## request at a time, and packets are not drawn until it arrives.
##
## Within an area the bits run x first, then y, then z, least significant bit of each byte first.
## The server drops the 4th dimension into a single layer, so areas are read as 3 dimensional.
## Their dimensions come from the cache.

## Width of the bit data texture. Bytes fill it row by row
const TEXTURE_WIDTH: int = 4096
## Header of a packet: version (u8), change counter (u16 LE)
const PACKET_HEADER_SIZE: int = 3
## The packet version this decodes
const SUPPORTED_PACKET_VERSION: int = 0
## How long to wait before fetching the context again after the server failed to give it
const CONTEXT_RETRY_SECONDS: float = 1.0

## Fired when the context changes. [param read_start_byte_indexes] maps cortical ID
## ([StringName]) to the byte index its bits start at. Empty when no context is known
signal visualization_context_changed(read_start_byte_indexes: Dictionary)

## Byte index each cortical area's bits start at, by cortical ID. Empty when no context is known
var read_start_byte_indexes: Dictionary:
	get: return _read_start_byte_indexes
## Change counter of the connectome structure the context is for, -1 when none is known
var context_change_counter: int:
	get: return _context_change_counter
## Bit data of the whole brain, as an R8 texture filled row by row. The same resource for as long
## as this exists, so materials can keep referencing it
var texture: ImageTexture:
	get: return _texture

var _read_start_byte_indexes: Dictionary = {}
var _context_change_counter: int = -1
var _is_context_request_in_flight: bool = false
## Goes up with every reset, so a context fetched before it is not applied after it
var _reset_count: int = 0
var _texture: ImageTexture = ImageTexture.new()
var _texture_size: Vector2i = Vector2i.ZERO


func _ready() -> void:
	_upload_bytes(PackedByteArray())


## Takes one visualization packet from the server. If its connectome structure is the one the
## context is for, its bits are pushed to the GPU. Otherwise the context is fetched again (if it
## is not being fetched already) and the packet is dropped. Returns whether the packet was used.
func ingest_visualization_packet(packet: PackedByteArray) -> bool:
	if packet.size() < PACKET_HEADER_SIZE:
		push_warning("[ZENOH] Visualization packet too short (%d bytes)" % packet.size())
		return false
	var version: int = packet.decode_u8(0)
	if version != SUPPORTED_PACKET_VERSION:
		push_warning("[ZENOH] Unsupported visualization packet version %d" % version)
		return false
	var change_counter: int = packet.decode_u16(1)
	if change_counter != _context_change_counter:
		_refresh_context_for(change_counter)
		return false
	_upload_bytes(packet.slice(PACKET_HEADER_SIZE))
	return true


## Forgets the context and clears the bit data, such as when the zenoh connection closes
func reset() -> void:
	_reset_count += 1
	# Closing the HTTP connection drops requests without them ever finishing
	_is_context_request_in_flight = false
	_context_change_counter = -1
	_set_context({})
	_upload_bytes(PackedByteArray())


## Fetches the context as a packet had [param change_counter], unless a fetch is already waiting on
## the server
func _refresh_context_for(change_counter: int) -> void:
	if _is_context_request_in_flight:
		return
	_is_context_request_in_flight = true
	var reset_count: int = _reset_count
	var context: Dictionary = await fetch_visualization_context()
	# The connection closed while waiting, nothing to apply it to
	if reset_count != _reset_count or not is_inside_tree():
		return
	if context.is_empty():
		push_warning("[ZENOH] Could not fetch the visualization context for change counter %d, retrying" % change_counter)
		await get_tree().create_timer(CONTEXT_RETRY_SECONDS).timeout
		# The next packet fetches it again
		if reset_count == _reset_count:
			_is_context_request_in_flight = false
		return
	_is_context_request_in_flight = false
	# May already be newer than the packet, whose successors then match it
	_context_change_counter = context["change_counter"]
	_set_context(context["read_start_byte_indexes"])


## Asks the server where each cortical area's bits start. Returns a Dictionary with change_counter
## (int), the connectome structure the context is for, and read_start_byte_indexes (Dictionary of
## cortical ID [StringName] to byte index [int]). Empty if the server did not give it
func fetch_visualization_context() -> Dictionary:
	var http_API: FEAGIHTTPAPI = FeagiCore.network.http_API
	if http_API == null or http_API.address_list == null:
		return {}
	var definition := APIRequestWorkerDefinition.define_single_GET_call(http_API.address_list.GET_corticalArea_visualizationContext)
	definition.number_of_retries_allowed = 0 # retried here instead, without affecting the HTTP health
	var worker := http_API.make_HTTP_call(definition)
	await worker.worker_done
	var output: FeagiRequestOutput = worker.retrieve_output_and_close()
	if not output.success:
		return {}
	var response: Dictionary = output.decode_response_as_dict()
	if not response.has("change_counter") or not response.get("read_start_byte_indexes") is Dictionary:
		return {}
	var read_start_byte_indexes: Dictionary = {}
	for cortical_ID in response["read_start_byte_indexes"]:
		read_start_byte_indexes[StringName(cortical_ID)] = int(response["read_start_byte_indexes"][cortical_ID])
	return {
		"change_counter": int(response["change_counter"]),
		"read_start_byte_indexes": read_start_byte_indexes,
	}


func _set_context(read_start_byte_indexes: Dictionary) -> void:
	_read_start_byte_indexes = read_start_byte_indexes
	visualization_context_changed.emit(_read_start_byte_indexes)


## Pushes [param bytes] to the shared texture, row by row. Its image is only replaced when the
## number of rows changes, otherwise it is updated in place
func _upload_bytes(bytes: PackedByteArray) -> void:
	var rows: int = maxi(1, ceili(float(bytes.size()) / float(TEXTURE_WIDTH)))
	var size := Vector2i(TEXTURE_WIDTH, rows)
	var padded := bytes.duplicate()
	padded.resize(size.x * size.y) # zero filled, so padding reads as voxels off
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, padded)
	if size == _texture_size:
		_texture.update(image)
		return
	_texture.set_image(image)
	_texture_size = size
