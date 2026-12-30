require "#{ENV.fetch('C_MRBGEM_DIR')}/lib/c_mrbgem"
require "#{ENV.fetch('C_MRBGEM_DIR')}/examples/kana/dictionary"

kana = CMrbgem::Build.fetch('https://github.com/kyoro/kana-c-mini', '8f4153cf2f4f4c6256e4968104e1c68926b32a8f')
mio = CMrbgem::Build.fetch('https://github.com/minishibakobo/rubymiotts', '1a90f926edd37e9fdcf6dae421806ec6593eb4a4')

work = CMrbgem::Build.dir('stackchan_voice')
dictionary = File.join(work, 'kana_dictionary.c')
File.write(dictionary, KanaDictionary.source("#{kana}/dictionaries/kana-228k.krd"))

CMrbgem::Build.gem('stackchan_voice',
  headers: ["#{__dir__}/stackchan_voice.h"],
  sources: ["#{__dir__}/stackchan_voice.c", "#{mio}/src/speak.c", *%w[jdict kana_c kana_num].map { "#{kana}/src/#{_1}.c" }, dictionary],
  includes: [__dir__, "#{mio}/src", "#{mio}/voices", "#{kana}/include"],
  license: ['MIT', 'Apache-2.0', 'BSD-3-Clause'],
  tool: ENV.fetch('SPINEL_MRBGEM_DIR'))
