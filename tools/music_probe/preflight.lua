return function(root)
  local major, minor = love.getVersion()
  assert(major == 11 and minor == 5, "LÖVE 11.5 required")
  local function file(name)
    local f = assert(io.open(root .. "/" .. name, "rb"))
    local bytes = f:read("*a")
    f:close()
    return love.filesystem.newFileData(bytes, name)
  end
  local signal_file, ogg_file = file("signal.wav"), file("signal.ogg")
  local wav = love.sound.newSoundData(signal_file)
  local ogg = love.sound.newSoundData(ogg_file)
  assert(ogg:getSampleRate() == 44100 and ogg:getChannelCount() == 2)
  local count = ogg:getSampleCount()
  assert(count == 66150 and count == wav:getSampleCount())
  local signal, error_power = 0, 0
  for i = 0, count - 1 do
    for ch = 1, 2 do
      local x, y = wav:getSample(i, ch), ogg:getSample(i, ch)
      signal = signal + x * x
      error_power = error_power + (x - y) ^ 2
    end
  end
  local snr = 10 * math.log10(signal / error_power)
  assert(snr >= 30, "Vorbis preflight SNR below 30 dB")
  local source = love.audio.newSource(ogg_file, "stream")
  local target = count - 4410
  source:setLooping(true)
  source:seek(target, "samples")
  assert(source:tell("samples") == target)
  assert(source:play())
  local stop = love.timer.getTime() + 1
  local wrapped
  repeat
    love.timer.sleep(0.01)
    wrapped = source:tell("samples")
  until wrapped < target or love.timer.getTime() >= stop
  assert(wrapped < target and source:isPlaying(), "stream did not loop")
  source:stop()
  source:release()
  print(
    ("LÖVE 11.5, 44100 Hz stereo, %d frames, SNR %.2f dB; seek %d, wrap %d"):format(
      count,
      snr,
      target,
      wrapped
    )
  )
end
