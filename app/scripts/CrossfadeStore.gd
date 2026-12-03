extends Reference
# Separate, bounded playback preference. No account, media or device data.
const MAX_BYTES = 1024
const POLICY = preload("res://scripts/CrossfadePolicy.gd")

func _policy():
    return POLICY.new()

func read(path):
    var file = File.new()
    if Directory.new().dir_exists(path):
        return {"ok": false, "found": true, "seconds": 0}
    if not file.file_exists(path):
        return {"ok": true, "found": false, "seconds": 0}
    if file.open(path, File.READ) != OK:
        return {"ok": false, "found": true, "seconds": 0}
    var length = file.get_len()
    if length < 1 or length > MAX_BYTES:
        file.close()
        return {"ok": false, "found": true, "seconds": 0}
    var data = file.get_as_text()
    file.close()
    var config = ConfigFile.new()
    if config.parse(data) != OK or not config.has_section_key("crossfade", "version") or not config.has_section_key("crossfade", "seconds"):
        return {"ok": false, "found": true, "seconds": 0}
    if config.get_value("crossfade", "version", 0) != 1:
        return {"ok": false, "found": true, "seconds": 0}
    var seconds = config.get_value("crossfade", "seconds", -1)
    if not _policy().valid_seconds(seconds):
        return {"ok": false, "found": true, "seconds": 0}
    return {"ok": true, "found": true, "seconds": int(seconds)}

func write(path, seconds):
    # Ordinary writes never overwrite an unreadable setting.
    if not _policy().valid_seconds(seconds) or not read(path).ok:
        return false
    var config = ConfigFile.new()
    config.set_value("crossfade", "version", 1)
    config.set_value("crossfade", "seconds", int(seconds))
    var temp = path + ".tmp"
    if config.save(temp) != OK:
        return false
    var staged = read(temp)
    var dir = Directory.new()
    if not staged.ok or not staged.found or staged.seconds != int(seconds) or not read(path).ok:
        dir.remove(temp)
        return false
    if dir.rename(temp, path) != OK:
        dir.remove(temp)
        return false
    return true
