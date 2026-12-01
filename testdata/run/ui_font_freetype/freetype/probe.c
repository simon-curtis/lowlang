#include <stdio.h>
#include <string.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_OUTLINE_H

static const unsigned long long offset = 14695981039346656037ULL;

static const long inter_sizes[] = { 1, 64, 333, 512, 640, 704, 768, 832, 896, 1024, 1280, 1536, 2048, 3072, 4096 };
static const long cff_sizes[] = { 1, 64, 333, 640, 768, 1024, 2048, 6400 };
static const long slants[] = { 0, 13933, -13107 };
static const long large_sizes[] = { 12800, 25600 };

static unsigned long long fold(unsigned long long h, long long v) {
    return (h ^ (unsigned long long)v) * 1099511628211ULL;
}

static unsigned long long glyph(FT_Face face, FT_UInt g, FT_Fixed slant, unsigned long long h) {
    FT_GlyphSlot slot = face->glyph;
    if (FT_Load_Glyph(face, g, FT_LOAD_NO_HINTING)) return fold(h, -1);
    if (slant != 0) {
        FT_Matrix m = { 0x10000, slant, 0, 0x10000 };
        FT_Outline_Transform(&slot->outline, &m);
    }
    if (FT_Render_Glyph(slot, FT_RENDER_MODE_NORMAL)) return fold(h, -1);
    FT_Bitmap *b = &slot->bitmap;
    long long head[4] = { b->width, b->rows, slot->bitmap_left, -slot->bitmap_top };
    for (int i = 0; i < 4; i++) h = fold(h, head[i]);
    for (unsigned r = 0; r < b->rows; r++)
        for (unsigned c = 0; c < b->width; c++) h = fold(h, b->buffer[(long)r * b->pitch + c]);
    return h;
}

static int digest(FT_Face face, const char *name, long size, long slant) {
    if (FT_Set_Char_Size(face, size, size, 0, 0)) return 1;
    unsigned long long h = offset;
    for (FT_UInt g = 0; g < (FT_UInt)face->num_glyphs; g++) h = glyph(face, g, slant, h);
    printf("%s %ld %ld %016llx\n", name, size, slant, h);
    return 0;
}

static int font(FT_Library lib, const char *path, const char *name, const long *sizes, int count, int large) {
    FT_Face face;
    if (FT_New_Face(lib, path, 0, &face)) {
        fprintf(stderr, "cannot open %s\n", path);
        return 1;
    }
    for (int i = 0; i < count; i++)
        for (int s = 0; s < 3; s++)
            if (digest(face, name, sizes[i], slants[s])) return 1;
    for (int i = 0; large && i < 2; i++)
        if (digest(face, name, large_sizes[i], 0)) return 1;
    FT_Done_Face(face);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: probe <InterVariable.ttf> <cff.otf> <composite.ttf>\n");
        return 2;
    }
    FT_Library lib;
    if (FT_Init_FreeType(&lib)) return 1;
    FT_Int major, minor, patch;
    FT_Library_Version(lib, &major, &minor, &patch);
    printf("freetype %d.%d.%d\n", major, minor, patch);
    if (font(lib, argv[1], "inter", inter_sizes, sizeof inter_sizes / sizeof *inter_sizes, 1)) return 1;
    if (font(lib, argv[2], "cff", cff_sizes, sizeof cff_sizes / sizeof *cff_sizes, 0)) return 1;
    if (font(lib, argv[3], "composite", inter_sizes, sizeof inter_sizes / sizeof *inter_sizes, 1)) return 1;
    FT_Done_FreeType(lib);
    return 0;
}
