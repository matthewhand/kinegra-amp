# Host-only FLAC playback regression: the pinned native decoder must produce a
# usable Godot stream with correct duration, rate, channels and non-silent PCM.
extends SceneTree

var failures=[]
func ck(ok,label):
    print(("PASS " if ok else "FAIL ")+label)
    if not ok:failures.append(label)

func _init():call_deferred("run")

func run():
    var path=OS.get_environment("FLAC_FIXTURE")
    ck(not path.empty(),"FLAC fixture path provided")
    if path.empty():
        quit(1);return
    var stream=load("res://scripts/NativeFlacLoader.gd").load_file(path)
    ck(stream!=null,"FLAC decodes to a Godot stream")
    if stream==null:
        print("FLAC_PLAYBACK_FAILURES=",failures.size())
        quit(1);return
    ck(stream is AudioStreamSample,"FLAC stream is AudioStreamSample")
    ck(stream.mix_rate==44100,"FLAC rate is 44100")
    ck(stream.stereo,"FLAC stream is stereo")
    ck(stream.get_length()>0.6 and stream.get_length()<0.9,"FLAC duration is reported")
    var peak=0
    for i in range(0,stream.data.size()-1,2):
        var value=stream.data[i] | (stream.data[i+1]<<8)
        if value>=32768:value-=65536
        peak=max(peak,abs(value))
    ck(peak>1000,"FLAC PCM is non-silent")
    print("FLAC_PLAYBACK_FAILURES=",failures.size())
    quit(1 if not failures.empty() else 0)
