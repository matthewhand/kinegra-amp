extends Reference
# Separate, bounded app-gain setting. No account, media or device data.
const SAFE_DB=-60.0
const MAX_BYTES=1024
func valid(value):
    return typeof(value) in [TYPE_INT,TYPE_REAL] and not is_nan(float(value)) and not is_inf(float(value)) and value>=-60 and value<=0
func read(path):
    var file=File.new()
    if Directory.new().dir_exists(path): return {"ok":false,"found":true,"db":SAFE_DB}
    if not file.file_exists(path): return {"ok":true,"found":false,"db":SAFE_DB}
    if file.open(path,File.READ)!=OK: return {"ok":false,"found":true,"db":SAFE_DB}
    var length=file.get_len()
    if length<1 or length>MAX_BYTES:
        file.close()
        return {"ok":false,"found":true,"db":SAFE_DB}
    var data=file.get_as_text();file.close()
    var config=ConfigFile.new()
    if config.parse(data)!=OK or config.get_value("volume","version",null)!=1:
        return {"ok":false,"found":true,"db":SAFE_DB}
    var db=config.get_value("volume","db",null)
    if not valid(db): return {"ok":false,"found":true,"db":SAFE_DB}
    return {"ok":true,"found":true,"db":float(db)}
func write(path,db):
    if not valid(db) or not read(path).ok: return false
    var config=ConfigFile.new()
    config.set_value("volume","version",1)
    config.set_value("volume","db",float(db))
    var temp=path+".tmp"
    if config.save(temp)!=OK: return false
    var staged=read(temp)
    var dir=Directory.new()
    if not staged.ok or not staged.found or not is_equal_approx(staged.db,float(db)) or not read(path).ok:
        dir.remove(temp)
        return false
    if dir.rename(temp,path)!=OK:
        dir.remove(temp)
        return false
    return true

# Explicit recovery only. Ordinary writes never overwrite an unreadable setting.
# Keep the original bytes until a staged replacement is validated and committed.
func recover(path,db):
    if not valid(db):return false
    if read(path).ok:return write(path,db)
    var dir=Directory.new()
    if dir.dir_exists(path):return false
    var backup=path+".invalid"
    var slot=0
    while File.new().file_exists(backup) or dir.dir_exists(backup):
        slot+=1
        if slot>32:return false
        backup=path+".invalid."+str(slot)
    var staged=path+".repair"
    var config=ConfigFile.new()
    config.set_value("volume","version",1)
    config.set_value("volume","db",float(db))
    if config.save(staged)!=OK:return false
    var readback=read(staged)
    if not readback.ok or not readback.found or not is_equal_approx(readback.db,float(db)):
        dir.remove(staged)
        return false
    if dir.rename(path,backup)!=OK:
        dir.remove(staged)
        return false
    if dir.rename(staged,path)!=OK:
        dir.rename(backup,path)
        dir.remove(staged)
        return false
    return true
