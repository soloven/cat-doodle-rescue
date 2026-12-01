class_name PurrAudio
extends AudioStreamPlayer

# 柔和低頻貓咪呼嚕音效合成器（使用 Godot 4 AudioStreamGenerator）
# 單一實例平滑淡入淡出，絕不重疊爆音，並遵守靜音開關

var is_muted: bool = false
var _is_purring: bool = false
var _fade_hold_timer: float = 0.0
var _gain: float = 0.0
var _phase_base: float = 0.0
var _phase_harm: float = 0.0
var _phase_breath: float = 0.0
var _lp_prev: float = 0.0
var _playback: AudioStreamGeneratorPlayback = null
var _sample_rate: float = 22050.0

func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _sample_rate
	gen.buffer_length = 0.12
	stream = gen
	volume_db = -6.0
	play()
	_playback = get_stream_playback() as AudioStreamGeneratorPlayback

func set_purring(active: bool) -> void:
	if active:
		_is_purring = true
		_fade_hold_timer = 0.5 # 手指離開後 0.5 秒平滑淡出
	else:
		_is_purring = false

func set_muted(muted: bool) -> void:
	is_muted = muted
	if is_muted:
		_gain = 0.0

func _process(delta: float) -> void:
	if _playback == null:
		return

	if _is_purring:
		_fade_hold_timer = 0.5
	elif _fade_hold_timer > 0.0:
		_fade_hold_timer = maxf(0.0, _fade_hold_timer - delta)

	var target_gain := 0.0
	if not is_muted:
		if _is_purring:
			target_gain = 0.34
		elif _fade_hold_timer > 0.0:
			# 0.5 秒線性平滑淡出
			target_gain = 0.34 * (_fade_hold_timer / 0.5)

	_gain = lerpf(_gain, target_gain, minf(1.0, delta * 10.0))
	_fill_buffer()

func _fill_buffer() -> void:
	var frames_available := _playback.get_frames_available()
	if frames_available <= 0:
		return

	var inc_base := TAU * 26.0 / _sample_rate    # 26 Hz 低頻呼嚕基頻
	var inc_harm := TAU * 52.0 / _sample_rate    # 52 Hz 柔和泛音
	var inc_breath := TAU * 0.48 / _sample_rate  # 緩慢呼吸起伏節奏

	for i in range(frames_available):
		if _gain < 0.0005:
			_playback.push_frame(Vector2.ZERO)
			continue

		_phase_base = fmod(_phase_base + inc_base, TAU)
		_phase_harm = fmod(_phase_harm + inc_harm, TAU)
		_phase_breath = fmod(_phase_breath + inc_breath, TAU)

		# 柔和的雙正弦低頻＋呼吸包絡＋極輕微低通濾波
		var breath_env := 0.55 + 0.45 * sin(_phase_breath)
		var raw := (sin(_phase_base) * 0.65 + sin(_phase_harm) * 0.28) * breath_env
		_lp_prev = lerpf(_lp_prev, raw, 0.25)
		var sample := clampf(_lp_prev * _gain, -0.45, 0.45)
		_playback.push_frame(Vector2(sample, sample))
