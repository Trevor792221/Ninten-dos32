; ---------------------------------------------------------------------------
; NESOS -- a small preemptive multitasking OS for the NES / Famicom
; Single assembly unit: every module is included here.
; ---------------------------------------------------------------------------
        .include "nesos.inc"

        .include "header.s"
        .include "post.s"
        .include "kernel.s"
        .include "video.s"
        .include "console.s"
        .include "keyboard.s"
        .include "famikey.s"
        .include "fs.s"
        .include "programs.s"
        .include "boot.s"
        .include "bios.s"
        .include "shell.s"
        .include "commands.s"
        .include "basic.s"
        .include "tape.s"
        .include "data.s"
        .include "diag.s"
        .include "ext.s"
        .include "nesp.s"
        .include "bios2.s"
        .include "nav.s"
