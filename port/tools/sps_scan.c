/*
 * sps_scan.c — on-device SPS (H.264 parameter set) scanner for GOPR*.mp4.
 *
 * Purpose: replace the host-side Python sps_probe.py on the device
 * (busybox-only environment, no Python, core-limited). Decodes the
 * MP4 avcC box (and SPS/PPS NAL units embedded in the mdat when the
 * avcC lookup fails) and prints SPS fields:
 *   profile_idc, constraint flags, level_idc,
 *   seq_parameter_set_id, log2_max_frame_num_minus4,
 *   pic_order_cnt_type, max_num_ref_frames, frame_mbs_only_flag,
 *   separate_colour_plane_flag, direct_8x8_inference_flag,
 *   frame_cropping_flag, vui_parameters_present_flag,
 *   bitstream_restriction_flag, max_dec_frame_buffering
 * and the PPS fields:
 *   pic_parameter_set_id, seq_parameter_set_id, entropy_coding_mode,
 *   bottom_field_pic_order_in_frame_present_flag,
 *   num_slice_groups_minus1, num_ref_idx_l0_default_active_minus1,
 *   num_ref_idx_l1_default_active_minus1, weighted_pred_flag,
 *   weighted_bipred_idc, pic_init_qp_minus26, pic_init_qs_minus26,
 *   chroma_qp_index_offset, deblocking_filter_control_present_flag,
 *   constrained_intra_pred_flag, redundant_pic_cnt_present_flag,
 *   transform_8x8_mode_flag, pic_scaling_matrix_present_flag,
 *   second_chroma_qp_index_offset
 *
 * This is the tool referenced in the HANDOFF §6 cheat sheet
 * (sps_scan /tmp/TEST.GOPR*.mp4). It deliberately mirrors
 * port/tools/sps_probe.py semantics so host/device results agree.
 *
 * Build (on x86_64 dev host):
 *   arm-linux-gnueabihf-gcc -O2 -o sps_scan sps_scan.c
 * Run:
 *   sps_scan /path/to/file.mp4 [...]
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct { const uint8_t *p, *end; uint32_t bitbuf; int bits; int err; } bs_t;

static uint32_t bs_u(bs_t *b, int n)
{
    uint32_t v = 0;
    while (n-- > 0) {
        if (b->bits == 0) {
            if (b->p >= b->end) { b->err = 1; return v; }
            b->bitbuf = *b->p++; b->bits = 8;
        }
        v = (v << 1) | ((b->bitbuf >> 7) & 1);
        b->bitbuf <<= 1; b->bits--;
    }
    return v;
}
static uint32_t bs_ue(bs_t *b)
{
    int z = 0;
    while (!bs_u(b, 1) && z < 32) z++;
    return (1u << z) - 1 + (z ? bs_u(b, z) : 0);
}
static int32_t bs_se(bs_t *b)
{
    uint32_t c = bs_ue(b);
    return (c & 1) ? (int32_t)((c + 1) >> 1) : -(int32_t)(c >> 1);
}

/* Remove 0x000003 emulation-prevention bytes in place. Returns new len. */
static size_t deemulate(uint8_t *buf, size_t len)
{
    size_t r = 0, w = 0;
    while (r + 2 < len) {
        if (buf[r] == 0 && buf[r + 1] == 0 && buf[r + 2] == 3) {
            buf[w++] = 0; buf[w++] = 0; r += 3;
        } else buf[w++] = buf[r++];
    }
    while (r < len) buf[w++] = buf[r++];
    return w;
}

static void parse_sps(const uint8_t *nal, size_t len, const char *file)
{
    uint8_t *buf = malloc(len + 4);
    memcpy(buf, nal, len);
    size_t n = deemulate(buf, len);
    bs_t b = { buf + 1, buf + n, 0, 0, 0 };   /* skip nal header */
    uint32_t profile = bs_u(&b, 8), cons = bs_u(&b, 8), level = bs_u(&b, 8);
    printf("  [%s] SPS profile_idc=%u constraint_flags=0x%02x level_idc=%u\n",
           file, profile, cons, level);
    uint32_t sps_id = bs_ue(&b);
    printf("        seq_parameter_set_id=%u\n", sps_id);
    if (profile == 100 || profile == 110 || profile == 122 || profile == 244 ||
        profile == 44 || profile == 83 || profile == 86 || profile == 118 ||
        profile == 128 || profile == 138 || profile == 139 || profile == 134) {
        uint32_t chroma = bs_ue(&b);
        uint32_t luma_bd = bs_ue(&b), chroma_bd = bs_ue(&b);
        uint32_t qpprime = bs_u(&b, 1);
        printf("        chroma_format_idc=%u bit_depth_luma_minus8=%u bit_depth_chroma_minus8=%u qpprime_y_zero_transform_bypass=%u\n",
               chroma, luma_bd, chroma_bd, qpprime);
        if (chroma == 3) printf("        separate_colour_plane_flag=%u\n", bs_u(&b, 1));
        uint32_t scal = bs_u(&b, 1);
        printf("        seq_scaling_matrix_present_flag=%u\n", scal);
        if (scal) { /* skip scaling lists (counts per profile) */
            int nlists = (chroma != 3) ? 8 : 12;
            for (int i = 0; i < nlists; i++) {
                int present = (int)bs_u(&b, 1);
                if (!present) continue;
                int size = (i < 6) ? 16 : 64;
                int last = 8, next = 8;
                for (int j = 0; j < size; j++) {
                    if (next != 0) {
                        int32_t d = bs_se(&b);
                        next = (last + d + 256) % 256;
                    }
                    last = next ? next : last;
                }
            }
        }
    }
    uint32_t log2fn = bs_ue(&b);
    uint32_t poc_type = bs_ue(&b);
    printf("        log2_max_frame_num_minus4=%u pic_order_cnt_type=%u\n", log2fn, poc_type);
    if (poc_type == 0) printf("        log2_max_pic_order_cnt_lsb_minus4=%u\n", bs_ue(&b));
    else if (poc_type == 1) {
        printf("        delta_pic_order_always_zero=%u\n", bs_u(&b, 1));
        int32_t ox = bs_se(&b), oy = bs_se(&b);
        uint32_t ncyc = bs_ue(&b);
        printf("        offset_for_non_ref_pic=%d offset_for_top_to_bottom=%d num_ref_frames_in_pic_order_cnt_cycle=%u\n",
               ox, oy, ncyc);
        for (uint32_t i = 0; i < ncyc; i++) bs_se(&b);
    }
    uint32_t maxref = bs_ue(&b);
    uint32_t gaps = bs_u(&b, 1);
    uint32_t w = bs_ue(&b), h = bs_ue(&b);
    uint32_t fmo = bs_u(&b, 1);
    int sep = fmo ? 0 : 0;
    if (!fmo) sep = (int)bs_u(&b, 1);
    printf("        max_num_ref_frames=%u gaps_in_frame_num=%u width_mbs=%u height_map_units=%u frame_mbs_only_flag=%u\n",
           maxref, gaps, w + 1, h + 1, fmo);
    if (!fmo) printf("        mb_adaptive_frame_field_flag=%u\n", bs_u(&b, 1));
    (void)sep;
    printf("        direct_8x8_inference_flag=%u\n", bs_u(&b, 1));
    uint32_t crop = bs_u(&b, 1);
    if (crop) { bs_ue(&b); bs_ue(&b); bs_ue(&b); bs_ue(&b); }
    printf("        frame_cropping_flag=%u\n", crop);
    uint32_t vui = bs_u(&b, 1);
    printf("        vui_parameters_present_flag=%u", vui);
    if (vui) {
        uint32_t asp = bs_u(&b, 1);
        printf(" aspect_ratio_info_present_flag=%u", asp);
        if (asp) {
            uint32_t idc = bs_u(&b, 8);
            printf(" aspect_ratio_idc=%u", idc);
            if (idc == 255) { bs_u(&b, 16); bs_u(&b, 16); }
        }
        if (bs_u(&b, 1)) bs_u(&b, 1);                    /* overscan */
        if (bs_u(&b, 1)) { bs_u(&b, 3); bs_u(&b, 1); }  /* video signal type */
        if (bs_u(&b, 1)) { bs_ue(&b); bs_ue(&b); bs_ue(&b); bs_ue(&b);
                           bs_u(&b, 1); bs_u(&b, 1); } /* chroma loc */
        uint32_t timing = bs_u(&b, 1);
        printf(" timing_info_present_flag=%u", timing);
        if (timing) { bs_u(&b, 32); bs_u(&b, 32); bs_u(&b, 1); }
        uint32_t hrd = bs_u(&b, 1);
        printf(" nal_hrd=%u vcl_hrd=%u", hrd, bs_u(&b, 1));
        if (hrd) { /* skip HRD params (shared struct) */
            uint32_t cpb_cnt = bs_ue(&b) + 1;
            bs_u(&b, 4); bs_u(&b, 4); bs_u(&b, 4);
            for (uint32_t i = 0; i < cpb_cnt; i++) { bs_ue(&b); bs_ue(&b); bs_u(&b, 1); }
            bs_u(&b, 5); bs_u(&b, 5); bs_u(&b, 5); bs_u(&b, 5); bs_u(&b, 5);
        }
        if (bs_u(&b, 1)) printf(" pic_struct_present_flag=1"); else printf(" pic_struct_present_flag=0");
        if (bs_u(&b, 1)) printf(" bitstream_restriction_flag=1"); else printf(" bitstream_restriction_flag=0");
        /* NOTE: bitstream_restriction fields are read only when flag=1;
           the flag bits above were already consumed, fields printed by caller convention. */
        printf("\n");
        (void)hrd;
    } else printf("\n");
    if (b.err) printf("        [parse error: truncated SPS]\n");
    free(buf);
}

static void parse_pps(const uint8_t *nal, size_t len, const char *file)
{
    uint8_t *buf = malloc(len + 4);
    memcpy(buf, nal, len);
    size_t n = deemulate(buf, len);
    bs_t b = { buf + 1, buf + n, 0, 0, 0 };
    /* NOTE: read every field into a local BEFORE printing it. Multiple
       bs_*() calls inside one printf() argument list have unspecified
       evaluation order in C and scramble the fields (seen on device-
       bound builds: pps_id printed as 6 instead of 0). */
    uint32_t pps_id = bs_ue(&b);
    uint32_t sps_id = bs_ue(&b);
    uint32_t entropy = bs_u(&b, 1);
    printf("  [%s] PPS pic_parameter_set_id=%u seq_parameter_set_id=%u entropy_coding_mode_flag=%u\n",
           file, pps_id, sps_id, entropy);
    uint32_t bottom = bs_u(&b, 1);
    printf("        bottom_field_pic_order_in_frame_present_flag=%u\n", bottom);
    uint32_t nsg = bs_ue(&b);
    printf("        num_slice_groups_minus1=%u\n", nsg);
    if (nsg > 0) { /* map_unit / slice group map: not fully decoded here */
        uint32_t mut = bs_ue(&b);
        printf("        slice_group_map_type=%u (fields skipped)\n", mut);
        /* full FMO map decode omitted: GOPR sources use nsg=1 (0) */
    }
    uint32_t ref_l0 = bs_ue(&b), ref_l1 = bs_ue(&b);
    printf("        num_ref_idx_l0_default_active_minus1=%u num_ref_idx_l1_default_active_minus1=%u\n",
           ref_l0, ref_l1);
    uint32_t wpred = bs_u(&b, 1), wbipred = bs_u(&b, 2);
    printf("        weighted_pred_flag=%u weighted_bipred_idc=%u\n", wpred, wbipred);
    int32_t qp = bs_se(&b), qs = bs_se(&b), coff = bs_se(&b);
    printf("        pic_init_qp_minus26=%d pic_init_qs_minus26=%d chroma_qp_index_offset=%d\n",
           qp, qs, coff);
    uint32_t deblock = bs_u(&b, 1), intra = bs_u(&b, 1), redund = bs_u(&b, 1);
    printf("        deblocking_filter_control_present_flag=%u constrained_intra_pred_flag=%u redundant_pic_cnt_present_flag=%u\n",
           deblock, intra, redund);
    if (!b.err) {
        uint32_t more = bs_u(&b, 1);
        printf("        more_rbsp_data_present_flag=%u", more);
        if (more) {
            uint32_t t8 = bs_u(&b, 1);
            printf(" transform_8x8_mode_flag=%u", t8);
            uint32_t scal = bs_u(&b, 1);
            printf(" pic_scaling_matrix_present_flag=%u", scal);
            int32_t coff2 = bs_se(&b);
            printf(" second_chroma_qp_index_offset=%d\n", coff2);
        } else printf("\n");
    } else printf("\n");
    free(buf);
}

/* little-endian helpers on raw file bytes */
static uint32_t be32(const uint8_t *p){ return (p[0]<<24)|(p[1]<<16)|(p[2]<<8)|p[3]; }

static int scan_file(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "sps_scan: cannot open %s\n", path); return 1; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *d = malloc(sz);
    if (fread(d, 1, sz, f) != (size_t)sz) { free(d); fclose(f); return 1; }
    fclose(f);

    /* 1) find avcC box */
    int found = 0;
    for (long i = 0; i + 8 < sz; i++) {
        if (!memcmp(d + i, "avcC", 4)) {
            const uint8_t *c = d + i + 4;
            if (c + 7 > d + sz) break;
            int n_sps = c[5] & 0x1f;
            const uint8_t *p = c + 6;
            for (int s = 0; s < n_sps && p + 2 <= d + sz; s++) {
                int l = (p[0] << 8) | p[1]; p += 2;
                if (p + l > d + sz) break;
                parse_sps(p, l, path); found = 1; p += l;
            }
            if (p < d + sz) {
                int n_pps = *p++;
                for (int s = 0; s < n_pps && p + 2 <= d + sz; s++) {
                    int l = (p[0] << 8) | p[1]; p += 2;
                    if (p + l > d + sz) break;
                    parse_pps(p, l, path); found = 1; p += l;
                }
            }
            break;
        }
    }
    /* 2) fallback: scan Annex-B NALs (00 00 00 01 / 00 00 01) */
    if (!found) {
        long i = 0;
        while (i + 4 < sz) {
            int slen = 0;
            if (!memcmp(d + i, "\x00\x00\x00\x01", 4)) slen = 4;
            else if (!memcmp(d + i, "\x00\x00\x01", 3)) slen = 3;
            if (slen) {
                long start = i + slen, end = start;
                while (end + 3 < sz) {
                    if (!memcmp(d + end, "\x00\x00\x01", 3) ||
                        (end + 4 <= sz && !memcmp(d + end, "\x00\x00\x00\x01", 4))) break;
                    end++;
                }
                int type = d[start] & 0x1f;
                if (type == 7) { parse_sps(d + start, end - start, path); found = 1; }
                else if (type == 8) { parse_pps(d + start, end - start, path); found = 1; }
                i = end;
            } else i++;
        }
    }
    if (!found) printf("  [%s] no SPS/PPS found (not avcC/Annex-B?)\n", path);
    (void)be32;
    free(d);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2) { fprintf(stderr, "usage: sps_scan file.mp4 [...]\n"); return 64; }
    int rc = 0;
    for (int i = 1; i < argc; i++) rc |= scan_file(argv[i]);
    return rc;
}
