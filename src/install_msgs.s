; install's failures, by F_E* (data.s, where v1.7's demos' data was)
fail_lo:   .lobytes fm_nonesp, fm_wifi, fm_http, fm_big, fm_fail, fm_quiet
fail_hi:   .hibytes fm_nonesp, fm_wifi, fm_http, fm_big, fm_fail, fm_quiet
fm_nonesp: .byte "no nesp32", 0
fm_wifi:   .byte "nesp32: no wi-fi", 0
fm_http:   .byte "the site said ", 0
fm_big:    .byte "too big", 0
fm_fail:   .byte "download failed", 0
fm_quiet:  .byte "nesp32 stopped", 0
