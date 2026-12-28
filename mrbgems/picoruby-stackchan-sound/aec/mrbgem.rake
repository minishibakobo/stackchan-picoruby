require_relative 'lib/pinned_file'

MRuby::Gem::Specification.new('picoruby-stackchan-aec') do |spec|
  spec.licenses = ['MIT', 'Apache-2.0', 'LicenseRef-Espressif-MIT']
  spec.author   = 'bash0C7'
  spec.summary  = 'The part of esp-sr that takes the speaker out of what the microphone hears'

  esp_sr = 'https://raw.githubusercontent.com/espressif/esp-sr/77f8309a37fae911809bb6385efc94506b70256e'
  dl_fft = 'https://components-file.espressif.com/components/espressif/dl_fft/0.6.0/espressif__dl_fft-v0.6.0.zip'
  archives = {
    'libaecnet.a' => ['aca381b04c670fc4a2424d11607fcd840eccaafa2044d31a5998302d25a9f8f5',
                      %w[esp_aec.c esp_aec_sr.c esp_aec3_dlfft_fp32.c esp_aec3_dlfft_s16.c esp_aec3_common.c]],
    'libesp_audio_processor.a' => ['4547cc254418e521b6933e5279752c7d9402e02297ce5c97a8aa23121fc9253f',
                                   %w[add_rvf_rvf_rvf_728.S div_rvf_rvf_rvf_728.S memcpy_int16_728.S memzero_int16_728.S
                                      mul_cvf_ccvf_cvf_728.S mul_cvf_cvf_cvf_728.S mul_cvf_rvf_cvf_728.S mul_rvf_rsf_rvf_728.S
                                      mul_rvf_rvf_rvf_728.S power_cvf_rvf_728.S sub_rsf_rvf_rvf_728.S sub_rvf_rvf_rvf_728.S
                                      add_rv16_rv16_rv16_728.S dl_audio_float2short_728.S dl_audio_get_float_q_728.S
                                      mul_rv16_rv16_rv16_728.S shiftl_rv16_rs16_rv16_728.S short2float_728.S]],
    'libdl_lib.a' => ['e3d25879e3831804bd418a32393efbade85fac17e3d2df5ccaa0314c485da248', %w[dl_tie728_memcpy.S]]
  }
  headers = {
    'esp_aec.h' => '936de2cdcb65a2600c4d993662a8f11fe251078c9e3f625d5b08689cd8337ccd',
    'esp_aec_iface.h' => 'dfe79a148f7b297b458bd3625ff48b6f4d63cae0398567d68799adb3fa798fee',
    'esp_aec_nlp.h' => '72a7bb61844cf77106fceecd08f45b8ee59b76c2f5cd559f015c710260d69105'
  }

  fetched = "#{build_dir}/fetched"
  members = "#{build_dir}/members"
  include = "#{build_dir}/include"
  fft = "#{build_dir}/dl_fft"
  [members, include, fft].each { |dir| FileUtils.mkdir_p(dir) }

  headers.each do |name, sha256|
    FileUtils.cp(PinnedFile.fetch("#{esp_sr}/include/esp32s3/#{name}", sha256, fetched), include, preserve: true)
  end
  archives.each do |name, (sha256, wanted)|
    archive = PinnedFile.fetch("#{esp_sr}/lib/esp32s3/#{name}", sha256, fetched)
    names = wanted.map { |member| "#{member}.obj" }
    sh build.archiver.command, 'xo', '--output', members, archive, *names, verbose: false
    spec.objs.concat(names.map { |member| "#{members}/#{member}" })
  end
  zip = PinnedFile.fetch(dl_fft, 'd7b6b5b7519dd7ec219dd1dfa22f9d12ec5f1835fca872f9ec29d2b0b84d27bd', fetched)
  sh 'unzip', '-qo', zip, '-d', fft, verbose: false

  spec.cc.include_paths.concat([include, "#{dir}/overlay", fft, "#{fft}/base", "#{fft}/base/isa"])
  spec.cc.defines << 'CONFIG_IDF_TARGET_ESP32S3=1'
  %w[dl_rfft_f32.c dl_rfft_s16.c base/dl_fft2r_fc32_ansi.c base/dl_fft4r_fc32_ansi.c base/dl_fft2r_sc16_ansi.c
     base/dl_fft2r_sc16_dif_ansi.c base/dl_fft_base.c base/isa/esp32s3/dl_fft2r_fc32_aes3.S
     base/isa/esp32s3/dl_fft4r_fc32_aes3.S base/isa/esp32s3/dl_fft2r_sc16_aes3.S].each do |source|
    object = objfile("#{build_dir}/dl_fft_objs/#{File.basename(source, '.*')}")
    file object => "#{fft}/#{source}" do |t|
      cc.run t.name, t.prerequisites.first, [], [], %w[-ffast-math -O2]
    end
    spec.objs << object
  end
end
