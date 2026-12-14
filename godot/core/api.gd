extends Node
## The game server's HTTP API (the same one the web version uses).
##
## Every call returns a Result: `ok`, the HTTP `status` (0 when the server couldn't be reached),
## the decoded JSON `data`, and an `error` message ready to show a player.

const DEFAULT_URL := "https://api.wildmouth.games/read-the-room"
const WEB_URL := "https://poliberry.github.io/ReadTheRoom/"
## The Wildmouth phone page: the audience types the room code there, or opens PHONE_URL + code.
const PHONE_URL := "https://play.wildmouth.games/"

## Server clock minus local clock in ms, estimated from response Date headers.
var server_offset := 0.0
var base_url := DEFAULT_URL

## Returns a bearer token (or "") before each authenticated request. Set by Auth.
var token_provider: Callable = func() -> String: return ""

class Result:
	var ok := false
	var status := 0
	var data: Variant = null
	var error := ""

	func _to_string() -> String:
		return "Result(%s %d %s)" % [ok, status, error if error else str(data).left(120)]


func _ready() -> void:
	var env := OS.get_environment("RTR_API_URL")
	if env:
		base_url = env
	base_url = base_url.trim_suffix("/")


## Local test server only: it accepts these headers in place of a real sign-in.
func _test_headers() -> PackedStringArray:
	var uid := OS.get_environment("RTR_TEST_USER")
	if not uid:
		return PackedStringArray()
	return PackedStringArray(["x-test-user: " + uid, "x-test-name: " + OS.get_environment("RTR_TEST_NAME")])


func request(method: String, path: String, body: Variant = null, auth := true, extra_headers := PackedStringArray()) -> Result:
	var headers := PackedStringArray(extra_headers)
	headers.append_array(_test_headers())
	if body != null:
		headers.append("content-type: application/json")
	if auth:
		var t: String = await token_provider.call()
		if t:
			headers.append("authorization: Bearer " + t)
	var http := HTTPRequest.new()
	http.timeout = 20.0
	http.accept_gzip = true
	add_child(http)
	var methods := {"GET": HTTPClient.METHOD_GET, "POST": HTTPClient.METHOD_POST, "PUT": HTTPClient.METHOD_PUT, "PATCH": HTTPClient.METHOD_PATCH, "DELETE": HTTPClient.METHOD_DELETE}
	var sent := Time.get_ticks_msec()
	var err := http.request(base_url + path, headers, methods.get(method, HTTPClient.METHOD_GET), JSON.stringify(body) if body != null else "")
	var r := Result.new()
	if err != OK:
		http.queue_free()
		r.error = "Can't reach the game server. Check your connection."
		return r
	var res: Array = await http.request_completed
	http.queue_free()
	var outcome: int = res[0]
	r.status = res[1]
	var res_headers: PackedStringArray = res[2]
	var raw: PackedByteArray = res[3]
	if outcome != HTTPRequest.RESULT_SUCCESS:
		r.status = 0
		r.error = "Can't reach the game server. Check your connection."
		return r
	_track_clock(res_headers, sent)
	var text := raw.get_string_from_utf8()
	r.data = JSON.parse_string(text) if text else {}
	if r.data == null:
		r.data = {}
	r.ok = r.status >= 200 and r.status < 300
	if not r.ok:
		var msg = r.data.get("error") if r.data is Dictionary else null
		r.error = str(msg) if msg else "Request failed (%d)" % r.status
	return r


func get_json(path: String, auth := true) -> Result:
	return await request("GET", path, null, auth)


func post(path: String, body: Variant = {}, auth := true) -> Result:
	return await request("POST", path, body, auth)


## Milliseconds since the epoch on the server's clock.
func server_now() -> float:
	return Time.get_unix_time_from_system() * 1000.0 + server_offset


func _track_clock(headers: PackedStringArray, sent_ticks: int) -> void:
	for h in headers:
		if h.to_lower().begins_with("date:"):
			var unix := _parse_http_date(h.substr(5).strip_edges())
			if unix <= 0:
				return
			var rtt := Time.get_ticks_msec() - sent_ticks
			var local_mid := Time.get_unix_time_from_system() * 1000.0 - rtt / 2.0
			# a Date header is whole seconds: on average half a second behind
			var est := unix * 1000.0 + 500.0 - local_mid
			server_offset = est if server_offset == 0.0 else server_offset * 0.7 + est * 0.3
			return


const _MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


## "Wed, 09 Dec 2026 09:27:31 GMT" -> unix seconds (0 if it doesn't parse).
func _parse_http_date(s: String) -> float:
	var p := s.split(" ", false)
	if p.size() < 5:
		return 0
	var t := p[4].split(":")
	if t.size() < 3:
		return 0
	var month := _MONTHS.find(p[2]) + 1
	if month == 0:
		return 0
	var dt := {"year": int(p[3]), "month": month, "day": int(p[1]), "hour": int(t[0]), "minute": int(t[1]), "second": int(t[2])}
	return Time.get_unix_time_from_datetime_dict(dt)


## Full URL for a player photo (API paths get the API host).
func photo_url(photo: Variant) -> String:
	if not photo:
		return ""
	var p := str(photo)
	return base_url + p if p.begins_with("/") else p


var _images := {}  # url -> Texture2D (or null while loading / failed)
var _image_waiters := {}  # url -> Array of callables


## Downloads raw bytes (images, sound clips). Returns an empty array on failure.
func fetch_bytes(url: String, auth := false) -> PackedByteArray:
	var headers := PackedStringArray()
	if auth:
		var t: String = await token_provider.call()
		if t:
			headers.append("authorization: Bearer " + t)
		headers.append_array(_test_headers())
	var http := HTTPRequest.new()
	http.timeout = 30.0
	add_child(http)
	if http.request(url, headers) != OK:
		http.queue_free()
		return PackedByteArray()
	var res: Array = await http.request_completed
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS or int(res[1]) >= 400:
		return PackedByteArray()
	return res[3]


## An image from a URL (or a data: URL), cached. Calls done(texture) — null if it can't load.
func image(url: String, done: Callable) -> void:
	if url == "":
		done.call(null)
		return
	if _images.has(url):
		done.call(_images[url])
		return
	if _image_waiters.has(url):
		_image_waiters[url].append(done)
		return
	_image_waiters[url] = [done]
	var bytes: PackedByteArray
	if url.begins_with("data:"):
		bytes = Marshalls.base64_to_raw(url.get_slice(",", 1))
	else:
		bytes = await fetch_bytes(url)
	var tex: Texture2D = decode_image(bytes)
	_images[url] = tex
	for cb in _image_waiters[url]:
		if cb.is_valid():
			cb.call(tex)
	_image_waiters.erase(url)


## PNG / JPEG / WebP bytes to a texture (null if none of them parse).
func decode_image(bytes: PackedByteArray) -> Texture2D:
	# sniff the format rather than trying each loader (each failure logs an engine error)
	if bytes.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	if err != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
