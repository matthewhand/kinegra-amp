# True two-stream crossfade regression (Dummy audio, generated tones).
# Verifies the incoming decoder overlaps the outgoing one for the requested
# fade, gains stay equal-power, and there is no silent boundary.
extends SceneTree

var failures=[]
var music=null
func ck(ok,label):
    print(("PASS " if ok else "FAIL ")+label)
    if not ok:failures.append(label)

func _init():call_deferred("run")

func run():
    var app=load("res://Main.tscn").instance()
    get_root().add_child(app)
    yield(create_timer(0.3),"timeout")
    music=app.offline_music
    music.playlists.set_availability([true,true,true,true])
    music.crossfade_seconds=2
    music._test_fixture_streams=true
    ck(music.next_player!=null,"second decoder player exists")
    music.stop()
    music.track_index=0
    music._load_track()
    ck(music.player.stream!=null,"first fixture stream loaded")
    ck(music.player.stream.get_length()>=8.0,"fixture is long enough to fade")
    music.play()
    ck(music.is_playing(),"playback started")
    # Jump close to the boundary without arming the manual-seek suppression.
    music.player.seek(music.player.stream.get_length()-2.4)
    var started_at=-1.0
    var promoted_at=-1.0
    var both=0
    var power_ok=true
    var start_silent=true
    var end_silent=true
    var elapsed=0.0
    while elapsed<5.0:
        yield(create_timer(0.02),"timeout")
        elapsed+=0.02
        if music._overlap_active and started_at<0.0:
            started_at=elapsed
            start_silent=music.next_player.volume_db<=-60.0
        if music._overlap_active and started_at>=0.0:
            both+=1
            var power=pow(db2linear(music.player.volume_db),2)+pow(db2linear(music.next_player.volume_db),2)
            if abs(power-1.0)>0.02:power_ok=false
        if music.track_index==1 and promoted_at<0.0:
            promoted_at=elapsed
            end_silent=music.player.volume_db>=-60.0 or music._overlap_active==false
            break
    ck(started_at>=0.0,"incoming stream started before boundary")
    ck(promoted_at>started_at,"overlap promoted to incoming track")
    var overlap=promoted_at-started_at
    ck(abs(overlap-2.0)<=0.05,"overlap within 50ms of requested fade ("+str(overlap)+"s)")
    ck(both>=10,"both streams played together")
    ck(power_ok,"equal-power gain through overlap")
    ck(start_silent,"incoming stream starts silent")
    ck(end_silent,"outgoing stream ends silent")
    ck(music.is_playing() and not music._overlap_active,"continuous playback after promotion")
    app._stop_all_music()
    print("CROSSFADE_OVERLAP_FAILURES=",failures.size())
    quit(1 if not failures.empty() else 0)
