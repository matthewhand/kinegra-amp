extends SceneTree
# Synthetic web route for a paused seek hold. No Music Assistant server.
class Runtime:
    extends Reference
    var active=true
    var sink=null
class Client:
    extends Reference
    var id="own-client"
    func status():return {"paired":true,"client_id":id}
class Facade:
    extends Reference
    var runtime=Runtime.new()
    var client=Client.new()
    var sink=null
class TestMain:
    extends "res://scripts/Main.gd"
var failures=[]
func check(ok,label):
    print("PAUSED_SEEK_WEB_"+("PASS_" if ok else "FAIL_")+label)
    if not ok:failures.append(label)
func _init():call_deferred("run")
func _snapshot(media_type="track"):
    return {"active":true,"state":"paused","current_id":"current","duration":100,"elapsed":20,"elapsed_updated":OS.get_unix_time(),"media_type":media_type}
func _bind(api,app,snapshot):
    api.queue_view={"id":7,"facade":app.sendspin_facade,"client":"own-client","snapshot":snapshot}
func _body(direction="forward",request_id="synthetic-seek-001"):
    return {"queue_id":7,"direction":direction,"request_id":request_id}
func run():
    var app=TestMain.new();get_root().add_child(app)
    yield(create_timer(.3),"timeout")
    app.sendspin_facade=Facade.new();app.ma_panel.sendspin_paired=true;app.ma_panel.sendspin_player_id="own-client"
    var api=app.web_remote.music_api
    check(api!=null and api.catalog==null,"music_api_starts_without_a_catalog")
    _bind(api,app,_snapshot())
    # The route sits behind the same bearer gate as queue move. A missing key
    # must be rejected before any hold is stored.
    var http=HTTPRequest.new();app.add_child(http)
    var payload=to_json(_body())
    var headers=PoolStringArray(["Host: 127.0.0.1:8765","Content-Type: application/json"])
    var sent=http.request("http://127.0.0.1:8765/api/queue/seek",headers,true,HTTPClient.METHOD_POST,payload)
    if sent!=OK:
        check(false,"paused_seek_auth_request_started")
    else:
        var result=yield(http,"request_completed")
        check(result[1]==401,"paused_seek_without_a_key_is_rejected")
    if not app.has_method("hold_paused_seek_at"):
        check(false,"paused_seek_hold_exists")
        print("PAUSED_SEEK_WEB_FAILURES=",failures.size());quit(1);return
    var accepted=api.route("POST","/api/queue/seek",_body())
    check(accepted.code==202 and accepted.body.get("state")=="loading","paused_seek_returns_a_pollable_job")
    var job=api.jobs.get(str(accepted.body.get("operation","")))
    var result_body=job.result if typeof(job)==TYPE_DICTIONARY else {}
    check(result_body.get("state")=="done" and api.active.empty() and api.catalog==null,"paused_seek_finishes_locally_without_a_server_call")
    var hold=app.paused_seek_hold
    check(typeof(hold)==TYPE_DICTIONARY and hold.get("item_id")=="current" and int(hold.get("position",-1))==30,"forward_hold_is_thirty_seconds")
    var again=api.route("POST","/api/queue/seek",_body())
    check(again.body.get("operation")==accepted.body.get("operation") and int(app.paused_seek_hold.get("position",-1))==30,"duplicate_request_does_not_stack_the_hold")
    _bind(api,app,_snapshot("radio"))
    var radio=api.route("POST","/api/queue/seek",_body("forward","synthetic-seek-radio"))
    var radio_job=api.jobs.get(str(radio.body.get("operation","")))
    var radio_result=radio_job.result if typeof(radio_job)==TYPE_DICTIONARY else {}
    check(radio_result.get("state")=="error" and "RADIO" in str(radio_result.get("message","")) and int(app.paused_seek_hold.get("position",-1))==30,"radio_seek_reports_a_reason_and_keeps_the_hold")
    check(api.mutation_busy()==false,"paused_seek_does_not_block_the_queue")
    app.queue_free();print("PAUSED_SEEK_WEB_FAILURES=",failures.size());quit(0 if failures.empty() else 1)
