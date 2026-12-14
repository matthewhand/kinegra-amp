# Host-only FLAC playback regression: generated native FLAC must decode into a
# usable Godot stream with correct duration, rate and non-silent PCM. Covers
# both stereo and mono sources; the bridge emits stereo PCM for both.
extends SceneTree

var failures=[]
func ck(ok,label):
    print(("PASS " if ok else "FAIL ")+label)
    if not ok:failures.append(label)

func _init():call_deferred("run")

func check_fixture(path,label,seconds):
    ck(not path.empty(),label+" fixture path provided")
    if path.empty():return
    var stream=load("res://scripts/NativeFlacLoader.gd").load_file(path)
    ck(stream!=null,label+" FLAC decodes to a Godot stream")
    if stream==null:return
    ck(stream is AudioStreamSample,label+" stream is AudioStreamSample")
    ck(stream.mix_rate==44100,label+" rate is 44100")
    ck(stream.stereo,label+" stream is stereo")
    ck(stream.get_length()>seconds-0.1 and stream.get_length()<seconds+0.1,label+" duration is reported")
    var peak=0
    for i in range(0,stream.data.size()-1,2):
        var value=stream.data[i] | (stream.data[i+1]<<8)
        if value>=32768:value-=65536
        peak=max(peak,abs(value))
    ck(peak>1000,label+" PCM is non-silent")

func run():
    check_fixture(OS.get_environment("FLAC_FIXTURE_STEREO"),"stereo",0.7)
    check_fixture(OS.get_environment("FLAC_FIXTURE_MONO"),"mono",0.5)
    print("FLAC_PLAYBACK_FAILURES=",failures.size())
    quit(1 if not failures.empty() else 0)
