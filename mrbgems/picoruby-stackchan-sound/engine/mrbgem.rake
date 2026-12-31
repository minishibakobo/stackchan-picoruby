require "#{ENV.fetch('C_MRBGEM_DIR')}/lib/c_mrbgem"

yomi = CMrbgem::Build.fetch('https://github.com/minishibakobo/picoruby-yomi', 'a350c04a480c2811d5625e7d4a1893319b521ef9')
mio = CMrbgem::Build.fetch('https://github.com/minishibakobo/rubymiotts', '1a90f926edd37e9fdcf6dae421806ec6593eb4a4')

dictionary = File.join(CMrbgem::Build.dir('stackchan_voice'), 'yomi_dictionary.c')
rows = File.binread("#{yomi}/dic/yomi-l.dic").bytes.each_slice(64).map { |row| row.join(',') }
File.write(dictionary, "#include <stdint.h>\nconst uint8_t yomi_dictionary[] = {\n#{rows.join(",\n")}\n};\nconst uint32_t yomi_dictionary_bytes = sizeof yomi_dictionary;\n")

CMrbgem::Build.gem('stackchan_voice',
  headers: ["#{__dir__}/stackchan_voice.h"],
  sources: ["#{__dir__}/stackchan_voice.c", "#{mio}/src/speak.c", "#{yomi}/src/yomi.c", dictionary],
  includes: [__dir__, "#{mio}/src", "#{mio}/voices", "#{yomi}/src"],
  license: ['MIT', 'Apache-2.0', 'BSD-3-Clause'],
  tool: ENV.fetch('SPINEL_MRBGEM_DIR'))
