extends Node
## BGM / SFX 播放。素材来自原版（BGM_Battle / BGM_Lobby / SFX_Clash* 等），
## 播放器池化，调用方只管传 stream，不关心节点生命周期。

const SFX_POOL_SIZE := 8

var _bgm: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_index := 0
var _bgm_loop := true


func _ready() -> void:
	_bgm = AudioStreamPlayer.new()
	_bgm.bus = "Master"
	_bgm.finished.connect(_on_bgm_finished)
	add_child(_bgm)
	for i in SFX_POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_pool.append(p)


func play_bgm(stream: AudioStream, loop := true) -> void:
	if stream == null or _bgm.stream == stream and _bgm.playing:
		return
	_bgm_loop = loop
	_bgm.stream = stream
	_bgm.play()


func _on_bgm_finished() -> void:
	# WAV 导出没有 loop 元数据，用播放结束信号手动重播实现循环
	if _bgm_loop and _bgm.stream:
		_bgm.play()


func _exit_tree() -> void:
	# 退出时释放 stream 引用，避免 "resources still in use at exit"
	_bgm.stop()
	_bgm.stream = null
	for p: AudioStreamPlayer in _sfx_pool:
		p.stop()
		p.stream = null


func stop_bgm() -> void:
	_bgm.stop()


func play_sfx(stream: AudioStream, volume_db := 0.0) -> void:
	if stream == null:
		return
	var p := _sfx_pool[_sfx_index]
	_sfx_index = (_sfx_index + 1) % SFX_POOL_SIZE
	p.stream = stream
	p.volume_db = volume_db
	p.play()


func apply_settings(settings: Dictionary) -> void:
	for key in ["bgm", "sfx"]:
		var bus := "Music" if key == "bgm" else "SFX"
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		var index := AudioServer.get_bus_index(bus)
		var volume := clampf(float(settings.get(key + "_volume", 1.0)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))
		AudioServer.set_bus_mute(index, not settings.get(key, true) or volume <= 0.0)
	_bgm.bus = "Music"
	for player in _sfx_pool:
		player.bus = "SFX"
