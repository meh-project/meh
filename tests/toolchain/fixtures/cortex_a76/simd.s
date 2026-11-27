// Signed widening and interleaved loads from auto-vectorised network code.
.text
sshll v0.8h, v1.8b, #7
sshll2 v2.4s, v3.8h, #15
sxtl v4.2d, v5.2s
sxtl2 v6.8h, v7.16b
saddw v8.8h, v9.8h, v10.8b
saddw2 v11.4s, v12.4s, v13.8h
saddl v14.2d, v15.2s, v16.2s
saddl2 v17.8h, v18.16b, v19.16b
ssubw v20.4s, v21.4s, v22.4h
ssubw2 v23.2d, v24.2d, v25.4s
ssubl v26.8h, v27.8b, v28.8b
ssubl2 v29.4s, v30.8h, v31.8h
uxtl v0.8h, v1.8b
uxtl2 v2.2d, v3.4s
uzp1 v4.8b, v5.8b, v6.8b
uzp2 v7.2d, v8.2d, v9.2d
trn1 v10.4h, v11.4h, v12.4h
trn2 v13.4s, v14.4s, v15.4s
ld2 {v31.8b, v0.8b}, [sp]
ld2 {v0.4h, v1.4h}, [x0], #16
ld2 {v14.4s, v15.4s}, [x2], x0
ld3 {v0.2s, v1.2s, v2.2s}, [x3]
ld3 {v29.8h, v30.8h, v31.8h}, [x4], #48
ld3 {v31.4s, v0.4s, v1.4s}, [x7], x30
ld4 {v0.16b, v1.16b, v2.16b, v3.16b}, [x8]
ld4 {v30.2d-v1.2d}, [x4], #64
ld4 {v4.8b-v7.8b}, [sp], x9
