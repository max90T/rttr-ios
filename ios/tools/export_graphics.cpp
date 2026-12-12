// Exports every bitmap of the Settlers II game files (and the RttR asset files) as PNG into sorted folders,
// plus a list file and contact sheets per folder. Local helper for looking at the graphics, not part of the game.
// usage: export_graphics <project root> <output dir>
#include <libsiedler2/Archiv.h>
#include <libsiedler2/ArchivItem_Bitmap_Shadow.h>
#include <libsiedler2/ArchivItem_BitmapBase.h>
#include <libsiedler2/ArchivItem_Bob.h>
#include <libsiedler2/ArchivItem_Font.h>
#include <libsiedler2/ArchivItem_Palette.h>
#include <libsiedler2/ColorBGRA.h>
#include <libsiedler2/libsiedler2.h>
#include <boost/filesystem/path.hpp>
#include <zlib.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <map>
#include <string>
#include <vector>
namespace fs = std::filesystem;
using namespace libsiedler2;

struct Rgba
{
    int w = 0, h = 0;
    std::vector<uint8_t> d; // RGBA
    Rgba(int w, int h, uint32_t fill = 0) : w(w), h(h), d(size_t(w) * h * 4)
    {
        for(size_t i = 0; i < d.size(); i += 4)
        {
            d[i] = fill >> 16 & 255;
            d[i + 1] = fill >> 8 & 255;
            d[i + 2] = fill & 255;
            d[i + 3] = fill >> 24 & 255;
        }
    }
};

static void writePng(const fs::path& p, const Rgba& im)
{
    std::vector<uint8_t> raw;
    raw.reserve((size_t(im.w) * 4 + 1) * im.h);
    for(int y = 0; y < im.h; y++)
    {
        raw.push_back(0);
        raw.insert(raw.end(), im.d.begin() + size_t(y) * im.w * 4, im.d.begin() + size_t(y + 1) * im.w * 4);
    }
    uLongf cl = compressBound(raw.size());
    std::vector<uint8_t> comp(cl);
    compress2(comp.data(), &cl, raw.data(), raw.size(), 6);
    comp.resize(cl);
    std::ofstream f(p, std::ios::binary);
    auto be32 = [](uint32_t v) {
        return std::string{char(v >> 24), char(v >> 16), char(v >> 8), char(v)};
    };
    auto chunk = [&](const char* t, const std::string& data) {
        std::string td = std::string(t, 4) + data;
        uint32_t crc = crc32(0, reinterpret_cast<const Bytef*>(td.data()), td.size());
        return be32(data.size()) + td + be32(crc);
    };
    std::string ihdr = be32(im.w) + be32(im.h) + std::string{8, 6, 0, 0, 0};
    f << "\x89PNG\r\n\x1a\n" << chunk("IHDR", ihdr) << chunk("IDAT", std::string(comp.begin(), comp.end()))
      << chunk("IEND", "");
}

// 3x5 digit font for the contact sheet labels
static const char* DIG[10] = {"111101101101111", "010110010010111", "111001111100111", "111001111001111", "101101111001001",
                              "111100111001111", "111100111101111", "111001001001001", "111101111101111", "111101111001111"};
static void label(Rgba& im, int x, int y, unsigned v)
{
    std::string s = std::to_string(v);
    for(char c : s)
    {
        for(int py = 0; py < 5; py++)
            for(int px = 0; px < 3; px++)
                if(DIG[c - '0'][py * 3 + px] == '1' && x + px < im.w && y + py < im.h)
                {
                    size_t i = (size_t(y + py) * im.w + x + px) * 4;
                    im.d[i] = im.d[i + 1] = im.d[i + 2] = 255;
                    im.d[i + 3] = 255;
                }
        x += 4;
    }
}

static const char* BLD[40] = {"Hauptquartier", "Baracke", "Wachhaus", "Kuerschner", "Wachturm", "Weinberg", "Winzerei", "Tempel",
                              "Gerberei", "Festung", "Granitmine", "Kohlemine", "Eisenmine", "Goldmine", "Aussichtsturm",
                              "Lederfabrik", "Katapult", "Holzfaeller", "Fischerei", "Steinbruch", "Foerster", "Schlachthaus",
                              "Jaeger", "Brauerei", "Waffenschmiede", "Metallwerkstatt", "Eisenschmelze", "Koehler",
                              "Schweinefarm", "Lagerhaus", "Unbenutzt", "Muehle", "Baeckerei", "Saegewerk", "Muenze", "Brunnen",
                              "Werft", "Bauernhof", "Eselzucht", "Hafen"};
static const char* PART[5] = {"Gebaeude", "Schatten", "Baugeruest", "Baugeruest-Schatten", "Tuer"};

enum class Kind { Plain, NationBuildings, BuildingIcons };

struct Entry
{
    std::string out;
    Kind kind;
};

static std::string typeName(const ArchivItem* it)
{
    if(dynamic_cast<const ArchivItem_Bitmap_Shadow*>(it))
        return "Schatten";
    if(auto* b = dynamic_cast<const ArchivItem_BitmapBase*>(it))
    {
        switch(b->getBobType())
        {
            case BobType::BitmapPlayer: return "Spielerfarbe";
            case BobType::BitmapRLE: return "RLE";
            case BobType::BitmapShadow: return "Schatten";
            default: return "Bitmap";
        }
    }
    return "?";
}

struct Sheet
{
    std::vector<std::pair<std::string, Rgba>> cells;
};

static Rgba toRgba(const ArchivItem_BitmapBase& b)
{
    Rgba im(std::max<int>(1, b.getWidth()), std::max<int>(1, b.getHeight()), 0);
    bool shadow = dynamic_cast<const ArchivItem_Bitmap_Shadow*>(&b) != nullptr;
    for(int y = 0; y < b.getHeight(); y++)
        for(int x = 0; x < b.getWidth(); x++)
        {
            ColorBGRA c = b.getPixel(x, y);
            size_t i = (size_t(y) * im.w + x) * 4;
            if(shadow)
            {
                im.d[i] = im.d[i + 1] = im.d[i + 2] = 0;
                im.d[i + 3] = c.getAlpha() ? 110 : 0;
            } else
            {
                im.d[i] = c.getRed();
                im.d[i + 1] = c.getGreen();
                im.d[i + 2] = c.getBlue();
                im.d[i + 3] = c.getAlpha();
            }
        }
    return im;
}

static Rgba paletteImage(const ArchivItem_Palette& p)
{
    Rgba im(256, 256, 0xFF000000);
    for(int i = 0; i < 256; i++)
        for(int y = 0; y < 16; y++)
            for(int x = 0; x < 16; x++)
            {
                auto c = p[i];
                size_t k = (size_t((i / 16) * 16 + y) * 256 + (i % 16) * 16 + x) * 4;
                im.d[k] = c.r;
                im.d[k + 1] = c.g;
                im.d[k + 2] = c.b;
                im.d[k + 3] = 255;
            }
    return im;
}

static std::string pad(unsigned v, int n = 4)
{
    std::string s = std::to_string(v);
    while(int(s.size()) < n)
        s = "0" + s;
    return s;
}

static bool isBlank(const Rgba& im)
{
    for(size_t i = 3; i < im.d.size(); i += 4)
        if(im.d[i])
            return false;
    return true;
}

static void writeSheetsImpl(const fs::path& dir, Sheet& sh, const std::string& prefix)
{
    sh.cells.erase(std::remove_if(sh.cells.begin(), sh.cells.end(), [](auto& c) { return isBlank(c.second); }), sh.cells.end());
    if(sh.cells.empty())
        return;
    int cw = 0, ch = 0;
    for(auto& c : sh.cells)
    {
        cw = std::max(cw, c.second.w);
        ch = std::max(ch, c.second.h);
    }
    int div = 1, upf = 1;
    while(cw / div > 150 || ch / div > 150)
        div++;
    if(div == 1 && std::max(cw, ch) < 56)
        upf = std::max(1, std::min(4, 120 / std::max(cw, ch)));
    cw = std::max(24, cw * upf / div);
    ch = std::max(10, ch * upf / div);
    const int pageItems = 250, gap = 4, lab = 7;
    int cols = std::max(1, std::min<int>(1500 / (cw + gap), 20));
    for(size_t page = 0; page * pageItems < sh.cells.size(); page++)
    {
        size_t from = page * pageItems, to = std::min(sh.cells.size(), from + pageItems);
        int n = int(to - from), rows = (n + cols - 1) / cols;
        Rgba sheet(cols * (cw + gap) + gap, rows * (ch + lab + gap) + gap, 0xFF2A2A30);
        for(int k = 0; k < n; k++)
        {
            int cx = gap + (k % cols) * (cw + gap), cy = gap + (k / cols) * (ch + lab + gap);
            for(int y = 0; y < ch; y++)
                for(int x = 0; x < cw; x++)
                {
                    size_t o = (size_t(cy + lab + y) * sheet.w + cx + x) * 4;
                    uint8_t v = ((x / 4 + y / 4) & 1) ? 0x46 : 0x3C;
                    sheet.d[o] = sheet.d[o + 1] = sheet.d[o + 2] = v;
                }
            auto& im = sh.cells[from + k].second;
            int dw = std::min(cw, im.w * upf / div), dh = std::min(ch, im.h * upf / div);
            for(int y = 0; y < dh; y++)
                for(int x = 0; x < dw; x++)
                {
                    size_t s = (size_t(y * div / upf) * im.w + x * div / upf) * 4;
                    if(!im.d[s + 3])
                        continue;
                    size_t o = (size_t(cy + lab + y) * sheet.w + cx + x) * 4;
                    float a = im.d[s + 3] / 255.f;
                    for(int c = 0; c < 3; c++)
                        sheet.d[o + c] = uint8_t(im.d[s + c] * a + sheet.d[o + c] * (1 - a));
                }
            label(sheet, cx, cy, unsigned(std::stoul(sh.cells[from + k].first)));
        }
        writePng(dir / (prefix + pad(unsigned(page + 1), 2) + ".png"), sheet);
    }
}

static void writeSheets(const fs::path& dir, Sheet& sh)
{
    // small symbols get their own enlarged sheet, bigger images a sheet at 1:1
    Sheet small, big;
    for(auto& c : sh.cells)
        (std::max(c.second.w, c.second.h) <= 48 ? small : big).cells.push_back(std::move(c));
    bool both = !small.cells.empty() && !big.cells.empty();
    writeSheetsImpl(dir, small, both ? "_Uebersicht_klein_vergroessert_" : "_Uebersicht_");
    writeSheetsImpl(dir, big, both ? "_Uebersicht_gross_" : "_Uebersicht_");
}

static unsigned long totalImages = 0;

static void walk(const Archiv& a, const fs::path& dir, Kind kind, std::ofstream& list, Sheet& sheet, bool font, int depth)
{
    for(size_t i = 0; i < a.size(); i++)
    {
        const ArchivItem* it = a[i];
        if(!it)
            continue;
        if(font && i > 0x24F && !(i >= 0x370 && i <= 0x4FF))
            continue;
        if(auto* pal = dynamic_cast<const ArchivItem_Palette*>(it))
        {
            fs::create_directories(dir);
            writePng(dir / (pad(unsigned(i)) + "_Palette.png"), paletteImage(*pal));
            list << i << "\tPalette\t256 Farben\n";
            continue;
        }
        if(auto* bmp = dynamic_cast<const ArchivItem_BitmapBase*>(it))
        {
            if(bmp->getWidth() == 0 || bmp->getHeight() == 0)
                continue;
            std::string name = pad(unsigned(i));
            if(kind == Kind::NationBuildings && i >= 250 && i < 250 + 5 * 40)
                name += std::string("_") + BLD[(i - 250) / 5] + "_" + PART[(i - 250) % 5];
            else if(kind == Kind::BuildingIcons && i < 40)
                name += std::string("_") + BLD[i];
            fs::create_directories(dir);
            Rgba im = toRgba(*bmp);
            writePng(dir / (name + ".png"), im);
            list << i << "\t" << name << "\t" << bmp->getWidth() << "x" << bmp->getHeight() << "\tAnker " << bmp->getNx() << "," << bmp->getNy()
                 << "\t" << typeName(it) << "\n";
            sheet.cells.emplace_back(std::to_string(i), std::move(im));
            totalImages++;
            continue;
        }
        if(auto* sub = dynamic_cast<const Archiv*>(it); sub && depth < 4)
        {
            bool isFont = dynamic_cast<const ArchivItem_Font*>(it) != nullptr;
            std::string nm = pad(unsigned(i)) + (isFont ? "_Schrift" : dynamic_cast<const ArchivItem_Bob*>(it) ? "_Bob" : "_Unterarchiv");
            list << i << "\t" << nm << "/ (Unterordner)\n";
            Sheet subSheet;
            std::ofstream subList;
            fs::create_directories(dir / nm);
            subList.open(dir / nm / "_Liste.txt");
            walk(*sub, dir / nm, kind, subList, subSheet, isFont, depth + 1);
            writeSheets(dir / nm, subSheet);
        }
    }
}

int main(int argc, char** argv)
{
    fs::path root = argv[1], out = argv[2];
    fs::path s2 = root / "S2", rttr = root / "s25client/data/RTTR/assets";
    ArchivItem_Palette* pal5 = nullptr;
    Archiv palArch;
    Load(boost::filesystem::path((s2 / "gfx/palette/pal5.bbm").string()), palArch);
    pal5 = dynamic_cast<ArchivItem_Palette*>(palArch[0]);

    std::map<std::string, Entry> map; // lowercase path relative to root
    auto add = [&](const std::string& rel, const std::string& dst, Kind k = Kind::Plain) { map[rel] = {dst, k}; };
    const std::map<std::string, std::string> nations = {{"rom", "Roemer"}, {"afr", "Afrikaner"}, {"jap", "Japaner"}, {"vik", "Wikinger"}};
    for(auto& [k, n] : nations)
    {
        add("S2/data/mbob/" + k + "_z.lst", "01_Gebaeude_Karte/" + n + "_Sommer", Kind::NationBuildings);
        add("S2/data/mbob/w" + k + "_z.lst", "01_Gebaeude_Karte/" + n + "_Winter", Kind::NationBuildings);
        add("S2/data/mbob/" + k + "_y.lst", "01_Gebaeude_Karte/Y-Dateien_Zweck_unklar/" + n + "_Sommer");
        add("S2/data/mbob/w" + k + "_y.lst", "01_Gebaeude_Karte/Y-Dateien_Zweck_unklar/" + n + "_Winter");
        add("S2/data/mbob/" + k + "_icon.lst", "02_Bau-Menue-Symbole/" + n, Kind::BuildingIcons);
        add("S2/data/mbob/" + k + "_bobs.lst", "03_Figuren_und_Tiere/" + n);
    }
    add("S2/data/mbob/wrom_bob.lst", "03_Figuren_und_Tiere/Roemer_Winter");
    add("S2/data/cbob/rom_bobs.lst", "03_Figuren_und_Tiere/Gemeinsame_Figuren_und_Aufsaetze_CBOB");
    add("S2/data/bobs/carrier.bob", "03_Figuren_und_Tiere/Traeger_carrier");
    add("S2/data/bobs/carrier2.bob", "03_Figuren_und_Tiere/Traeger_carrier2");
    add("S2/data/bobs/jobs.bob", "03_Figuren_und_Tiere/Berufe_jobs");
    add("S2/data/bobs/boat.lst", "04_Schiffe_und_Boote/boat");
    add("S2/data/boot_y.lst", "04_Schiffe_und_Boote/boot_y");
    add("S2/data/boot_z.lst", "04_Schiffe_und_Boote/boot_z");
    add("S2/data/bootbobs.lst", "04_Schiffe_und_Boote/bootbobs");
    for(int i = 0; i < 3; i++)
    {
        add("S2/data/map_" + std::to_string(i) + "_z.lst", "05_Landschaft_und_Objekte/Landschaft_" + std::to_string(i) + "_map_z");
        add("S2/data/map_" + std::to_string(i) + "_y.lst", "05_Landschaft_und_Objekte/Landschaft_" + std::to_string(i) + "_map_y");
        add("S2/data/map0" + std::to_string(i) + ".lst", "05_Landschaft_und_Objekte/map0" + std::to_string(i));
    }
    for(const char* m : {"mapbobs", "mapbobs0", "mapbobs1"})
        add(std::string("S2/data/") + m + ".lst", std::string("05_Landschaft_und_Objekte/") + m);
    for(int i = 0; i < 6; i++)
        add("S2/data/mis" + std::to_string(i) + "bobs.lst", "06_Missionen/mis" + std::to_string(i) + "bobs");
    add("S2/data/io/io.dat", "07_Menue_und_Fenster/IO_Menue-Elemente_Symbole_Texturen");
    add("S2/data/io.lst", "07_Menue_und_Fenster/io.lst");
    add("S2/data/resource.dat", "07_Menue_und_Fenster/RESOURCE_Fensterrahmen_und_Steuerelemente");
    add("S2/data/io/editio.dat", "08_Editor/editio");
    add("S2/data/editres.dat", "08_Editor/editres");
    add("S2/data/editbob.lst", "08_Editor/editbob");
    add("S2/data/io/font14.fnt", "09_Schriften/Original_font14");
    add("S2/data/credits.lst", "10_Abspann/credits");
    add("S2/data/masks/masks000.dat", "11_Texturen_und_Masken/masks000");
    add("S2/data/animdat/rom_anim.dat", "11_Texturen_und_Masken/rom_anim");
    for(const char* g : {"gou5", "gou6", "gou7", "gouraud", "gouraud0", "gouraud1"})
        add(std::string("S2/data/textures/") + g + ".dat", std::string("11_Texturen_und_Masken/Gouraud_") + g);
    for(const char* t : {"tex5", "tex6", "tex7", "textur_0", "textur_3"})
        add(std::string("S2/gfx/textures/") + t + ".lbm", std::string("11_Texturen_und_Masken/Terrain_") + t);
    for(const char* p : {"pal5", "pal6", "pal7", "paletti0", "paletti1", "paletti8"})
        add(std::string("S2/gfx/palette/") + p + ".bbm", std::string("13_Paletten/") + p);
    // RttR own assets
    add("assets/base/fonts.lst", "20_RttR_Zusatzgrafiken/Schriften_fonts");
    add("assets/base/colors.act", "20_RttR_Zusatzgrafiken/Palette_Spielerfarben_colors");
    add("assets/base/charburner.lst", "20_RttR_Zusatzgrafiken/Koehlerei_charburner");
    add("assets/base/charburner_bobs.lst", "20_RttR_Zusatzgrafiken/Koehlerei_charburner_bobs");
    add("assets/base/wine_bobs.lst", "20_RttR_Zusatzgrafiken/Wein-Addon_wine_bobs");
    add("assets/base/leather_bobs.lst", "20_RttR_Zusatzgrafiken/Leder-Addon_leather_bobs");
    add("assets/base/rttr.lst", "20_RttR_Zusatzgrafiken/rttr");
    add("assets/base/logo.bmp", "20_RttR_Zusatzgrafiken/Logo_Menue_Splash/logo");
    add("assets/base/menu.bmp", "20_RttR_Zusatzgrafiken/Logo_Menue_Splash/menu");
    add("assets/base/splash.bmp", "20_RttR_Zusatzgrafiken/Logo_Menue_Splash/splash");
    for(const char* o : {"MAP_0_Z", "MAP_1_Z", "MAP_2_Z", "ROM_ICON", "AFR_ICON", "JAP_ICON", "VIK_ICON"})
        add(std::string("assets/overrides/") + o + ".LST", std::string("21_RttR_Ueberschreibungen_overrides/") + o,
            std::string(o).find("_ICON") != std::string::npos ? Kind::BuildingIcons : Kind::Plain);
    add("assets/nations/Babylonians/bab_icon.lst", "22_Babylonier/bab_icon", Kind::BuildingIcons);
    add("assets/nations/Babylonians/bab_z.lst", "22_Babylonier/bab_z_Gebaeude_Sommer", Kind::NationBuildings);
    add("assets/nations/Babylonians/wbab_z.lst", "22_Babylonier/wbab_z_Gebaeude_Winter", Kind::NationBuildings);
    add("assets/nations/Babylonians/charburner.lst", "22_Babylonier/charburner");
    // mission maps / pictures / single BMP folders: add by scanning
    for(auto& e : fs::recursive_directory_iterator(s2 / "gfx/pics"))
        if(e.is_regular_file())
        {
            std::string rel = fs::relative(e.path(), root).string(), low = rel;
            std::transform(low.begin(), low.end(), low.begin(), ::tolower);
            bool mis = low.find("/mission/") != std::string::npos;
            add(rel, std::string(mis ? "12_Hintergruende_und_Bilder/Missionskarten/" : "12_Hintergruende_und_Bilder/") + e.path().stem().string());
        }
    for(auto& e : fs::recursive_directory_iterator(s2 / "gfx/pics2"))
        if(e.is_regular_file())
            add(fs::relative(e.path(), root).string(), "12_Hintergruende_und_Bilder/" + e.path().stem().string());
    for(const char* sub : {"io_new", "fireworks", "map_new"})
        for(auto& e : fs::directory_iterator(rttr / "base" / sub))
            if(e.is_regular_file() && e.path().extension() == ".bmp")
                add("assets/" + fs::relative(e.path(), rttr).string(),
                    std::string("20_RttR_Zusatzgrafiken/") + (std::string(sub) == "io_new" ? "Symbole_neu_io_new" : std::string(sub) == "fireworks" ? "Feuerwerk_fireworks" : "Karte_neu_map_new") + "/" + e.path().stem().string());

    auto lower = [](std::string s) { std::transform(s.begin(), s.end(), s.begin(), ::tolower); return s; };
    std::map<std::string, fs::path> real; // lowercase -> real path (case-insensitive file system aware)
    for(auto base : {s2, rttr})
        for(auto& e : fs::recursive_directory_iterator(base))
            if(e.is_regular_file())
            {
                std::string rel = fs::relative(e.path(), root).string();
                if(base == rttr)
                    rel = "assets/" + fs::relative(e.path(), rttr).string();
                real[lower(rel)] = e.path();
            }
    std::ofstream index(out / "Gesamtliste.txt");
    int done = 0, missing = 0;
    for(auto& [rel, ent] : map)
    {
        auto it = real.find(lower(rel));
        if(it == real.end())
        {
            printf("fehlt: %s\n", rel.c_str());
            missing++;
            continue;
        }
        Archiv arch;
        int err = Load(boost::filesystem::path(it->second.string()), arch, pal5);
        if(err)
        {
            printf("Ladefehler %d: %s\n", err, rel.c_str());
            continue;
        }
        fs::path dir = out / ent.out;
        fs::create_directories(dir);
        std::ofstream list(dir / "_Liste.txt");
        list << "Quelle: " << rel << "\nIndex\tName\tGroesse\tAnker\tTyp\n";
        Sheet sheet;
        auto before = totalImages;
        walk(arch, dir, ent.kind, list, sheet, false, 0);
        writeSheets(dir, sheet);
        index << ent.out << "\t" << rel << "\t" << (totalImages - before) << " Bilder\n";
        if(totalImages == before && fs::is_empty(dir))
            ;
        done++;
    }
    printf("%d Dateien exportiert, %d fehlen, %lu Bilder gesamt\n", done, missing, totalImages);
}
