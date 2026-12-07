# The WoW mock lays frames out like the client: anchors, sizes and scales resolve to
# screen positions, so layout code (the TV and console) can be tested and screenshotted.
import os
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))


def fresh(pw=1920, ph=1080, ui=1.0):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(open(os.path.join(HERE, 'wowmock.lua')).read())
    L.globals().MOCK.setScreen(pw, ph, ui)
    return L


def close(a, b, eps=1e-6):
    assert abs(a - b) < eps, (a, b)


def test_uiparent_size():
    L = fresh(1920, 1080, 0.75)
    U = L.globals().UIParent
    close(U.GetEffectiveScale(U), 0.75)
    close(U.GetHeight(U), 768 / 0.75)
    close(U.GetWidth(U), 768 * 1920 / 1080 / 0.75)


def test_scale_chain():
    L = fresh(1920, 1080, 0.75)
    f = L.eval('function() local a = CreateFrame("Frame", nil, UIParent); a:SetScale(2); '
               'local b = CreateFrame("Frame", nil, a); return b end')()
    close(f.GetEffectiveScale(f), 1.5)


def test_anchor_resolution():
    L = fresh(1920, 1080, 1.0)
    f = L.eval('function() local f = CreateFrame("Frame", nil, UIParent); f:SetScale(2); f:SetSize(100, 50); '
               'f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 10, -20); return f end')()
    close(f.GetLeft(f), 10)
    close(f.GetTop(f), 768 / 2 - 20)
    left, bottom, w, h = L.globals().MOCK.rect(f)
    close(w, 200 * 1080 / 768)
    close(h, 100 * 1080 / 768)
    close(left, 20 * 1080 / 768)
    close(bottom + h, 1080 - 40 * 1080 / 768)


def test_all_points_across_scales():
    L = fresh(2560, 1440, 1.0)
    a, b = L.eval('function() local f2 = CreateFrame("Frame", nil, UIParent); f2:SetScale(3); f2:SetSize(40, 30); '
                  'f2:SetPoint("CENTER", UIParent, "CENTER", 5, 7); '
                  'local f = CreateFrame("Frame", nil, UIParent); f:SetAllPoints(f2); return f, f2 end')()
    ra, rb = L.globals().MOCK.rect(a), L.globals().MOCK.rect(b)
    for x, y in zip(ra, rb): close(x, y)
    close(a.GetWidth(a), 120)


def test_texture_follows_parent_and_two_points():
    L = fresh(1920, 1080, 1.0)
    t = L.eval('function() local f = CreateFrame("Frame", nil, UIParent); f:SetSize(200, 100); '
               'f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0); '
               'local t = f:CreateTexture(nil, "ARTWORK"); t:SetPoint("TOPLEFT", 10, -10); '
               't:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 5); return t end')()
    close(t.GetWidth(t), 170)
    close(t.GetHeight(t), 85)
    close(t.GetLeft(t), 10)
    close(t.GetBottom(t), 5)


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_'):
            fn(); print('ok', name)
    print('MOCK LAYOUT TESTS PASSED')
