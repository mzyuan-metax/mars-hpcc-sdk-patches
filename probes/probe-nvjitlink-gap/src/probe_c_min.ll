target triple = "htc-mars-hpcchca"
target datalayout = "e-p:64:64-p1:64:64-p2:32:32-p3:32:32-p4:64:64-p5:32:32-p6:32:32-i64:64-v16:16-v24:32-v32:32-v48:64-v96:128-v192:256-v256:256-v512:512-v1024:1024-v2048:2048-n32:64-S32-A5-G1-ni:7"

; 探针 C 第一步最小设备 IR 样本：单 kernel 风格函数（float 加），
; target triple 取自 SDK 自带 hpcc_htcore1000_kernellib.bc 实测值。
define void @probe_add(ptr %out, ptr %a, ptr %b) {
entry:
  %va = load float, ptr %a
  %vb = load float, ptr %b
  %vs = fadd float %va, %vb
  store float %vs, ptr %out
  ret void
}