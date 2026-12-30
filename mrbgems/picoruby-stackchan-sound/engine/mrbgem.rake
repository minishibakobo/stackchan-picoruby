require "#{ENV.fetch('C_MRBGEM_DIR')}/lib/c_mrbgem"
require "#{ENV.fetch('C_MRBGEM_DIR')}/examples/kana/dictionary"

kana = CMrbgem::Build.fetch('https://github.com/kyoro/kana-c-mini', '8f4153cf2f4f4c6256e4968104e1c68926b32a8f')
koyori = CMrbgem::Build.fetch('https://github.com/yossy79/Koyori-TTS-Nano', '5c923f01cc77edd9ccd8f4e3f8e8b6beb5d91c88')
hyo = CMrbgem::Build.fetch('https://github.com/minishibakobo/hyo-tts', '14c4b68d50b75b85bfcd260d88e522fc6066afbb')

work = CMrbgem::Build.dir('stackchan_voice')
tree = File.join(work, 'koyori')
FileUtils.rm_rf(tree)
%w[src models speakers].each do |part|
  FileUtils.mkdir_p(tree)
  FileUtils.cp_r(File.join(koyori, part), tree)
end
FileUtils.cp_r(File.join(__dir__, 'overlay', '.'), tree)

FileUtils.cp(%w[src/speak.h src/speak.c src/hyo.h src/kana.h src/tune.h voices/m-mio-net-5297.h].map { File.join(hyo, _1) }, File.join(tree, 'src'))

model = File.join(tree, 'src', 'a34.h')
in_static_ram = 'static float H[Max][96],T[Max][96],input[Max][18];'
source = File.read(model)
raise "#{model} no longer declares #{in_static_ram}" unless source.include?(in_static_ram)
File.write(model, source.sub(in_static_ram, 'static float (*H)[96],(*T)[96],(*input)[18];'))

dictionary = File.join(work, 'kana_dictionary.c')
File.write(dictionary, KanaDictionary.source("#{kana}/dictionaries/kana-228k.krd"))

CMrbgem::Build.gem('stackchan_voice',
  headers: ["#{tree}/src/stackchan_voice.h"],
  sources: [*%w[stackchan_voice KoyoriVoice frontend/reading].map { "#{tree}/src/#{_1}.cpp" },
            *%w[stackchan_table speak].map { "#{tree}/src/#{_1}.c" },
            *%w[jdict kana_c kana_num].map { "#{kana}/src/#{_1}.c" }, dictionary],
  includes: ["#{tree}/src", "#{kana}/include"],
  license: ['MIT', 'Apache-2.0', 'BSD-3-Clause', 'LicenseRef-Koyori-Model-2.0'],
  tool: ENV.fetch('SPINEL_MRBGEM_DIR'))
