--[[
  ZeProxy CEK GEMS - versi Creative Growtopia (CGT) APK v1.55

  Menu     : jendela ZeProxy di layar (perintah chat juga bisa)
  Awal     : berdiri di tempat chand, tekan SET CHAND 1, ulangi untuk CHAND 2
  Alur     : 1. TAKE BET  2. PUT CHAND  3. pecah chand, CEK GEMS
             4. ada pemenang -> take gems -> bayar (otomatis)
  PENTING  : jalankan script dulu, BARU pemain menaruh bet di lantai
  Perintah : /ambil /chand /set1 /set2 /hapuschand /settax /idchand /cek /gems /bayar
             /blocksdb /reset /wr /tag /antilag /convert /cekapi
]]

---------------- PENGATURAN ----------------
local TAG       = "`#[ZeProxy]`w : " -- tag pink terang, lalu teks putih
local MODE      = "tinggi"         -- "rendah" kalau angka kecil yang menang
local MAKS      = 21               -- di atas ini kalah; kalau dua-duanya di atas, yang paling kecil menang
local TAX       = 5                -- persen
local AUTO_DROP = true             -- bayar otomatis setelah cek
local AUTO_GEMS = true             -- ambil gems sebelum bayar
local AUTO_CHAND = true            -- pasang chand setelah take bet
local BLOCK_SDB = true             -- blokir Super Duper Broadcast
local PER_BARIS = false            -- true: wrench hanya menghitung baris yang di-tap
local LEBAR     = 8                -- jangkauan ke kiri/kanan dari tengah (tile)
local TINGGI    = 5                -- jangkauan ke atas/bawah dari tengah (tile)
local JEDA      = 100              -- ms, dasar jeda antar aksi (sebelum anti-lag)
local GERAK     = 100              -- ms, dasar jeda cek pergerakan/hasil aksi
local ANTI_LAG  = true             -- true: delay otomatis naik/turun sesuai kondisi koneksi
local LAG_MAKS  = 4.0              -- batas atas pengali delay saat lag parah

---------------- ID ITEM ----------------
local GEMS, WL, DL, BGL, WRENCH = 112, 242, 1796, 7188, 32
local CHAND, MEGAPHONE, TELEPON = 340, 2480, 53785 -- TELEPON: ID objek telepon di dunia
local ICON_GEMS = 112              -- ganti kalau mau ikon gems pink lain
local NILAI = { [WL] = 1, [DL] = 100, [BGL] = 10000 }

if not GetLocal() then
  LogToConsole(TAG .. "`4Masuk ke world dulu, lalu jalankan script.")
  return
end

---------------- DATA ----------------
local tengah, ronde, pemenang
local lama = {}                    -- gems lama yang tidak ikut dihitung
local posChand = {}                -- 2 posisi chandelier: [1] dan [2]
local sibuk, wrenchAktif = false, true
local modeIdChand, pakaiTag = false, true
local posTax                       -- tile tempat tax di-drop
local mintaDrop                    -- terisi saat menunggu dialog drop
local bukaAsli = false             -- loloskan social portal asli

---------------- PENYESUAIAN CGT ----------------
local function jam() return (os and os.clock) and os.clock() or 0 end

local function tileDi(x, y) -- GetTile CGT error kalau di luar world
  local ok, t = pcall(GetTile, x, y)
  if ok and t then return t end
  return { fg = -1, bg = 0 }
end

-- kirim paket raw, netid diisi otomatis
local function raw(p)
  p.netid = p.netid or GetLocal().netid
  SendPacketRaw(false, p)
end

-- item di lantai: pakai GetObjectList kalau ada, kalau tidak dicatat dari paket drop
local lantai, paketDrop = {}, nil

local function daftarObjek()
  if GetObjectList then return GetObjectList() end
  return lantai
end

local function jumlahDrop(v)
  v = v or 1
  if v > 100000 and string.unpack then v = string.unpack("f", string.pack("I4", v)) end
  return math.floor(v)
end

local function onTank(p)
  if p.type ~= 14 then return false end
  paketDrop = p
  if p.netid == -1 then -- item baru jatuh
    local oid = GetWorld().lastoid + 1
    lantai[oid] = { oid = oid, id = p.value, amount = jumlahDrop(p.padding4), pos = { x = p.x, y = p.y } }
  elseif p.netid == -3 then -- jumlah tumpukan berubah
    for _, o in pairs(lantai) do
      if o.id == p.value and math.abs(o.pos.x - p.x) < 1 and math.abs(o.pos.y - p.y) < 1 then
        o.amount = jumlahDrop(p.padding4)
      end
    end
  elseif p.netid > 0 then -- item diambil
    lantai[p.value] = nil
  end
  return false
end

---------------- BANTUAN ----------------
local function log(s) LogToConsole(TAG .. s) end
local function kirim(s) SendPacket(2, "action|input\ntext|" .. s) end
local function umum(s) kirim(TAG .. s) end

local function punya(id)
  for _, item in pairs(GetInventory()) do
    if item.id == id then return math.floor(item.amount) end
  end
  return 0
end

local function nilaiTas()
  return punya(WL) + punya(DL) * 100 + punya(BGL) * 10000
end

---------------- ANTI LAG ----------------
-- pengali delay: naik kalau aksi sering telat/gagal, turun pelan-pelan kalau lancar lagi
local lagKali, lagStreak, lagTerakhirLapor = 1.0, 0, 0

local function gerak() return math.floor(GERAK * lagKali) end
local function jeda() return math.floor(JEDA * lagKali) end
local function skalaMs(ms) return math.floor(ms * lagKali) end
local function cobaMaks(dasar) return math.ceil(dasar * lagKali) end

local function lapor(berhasil, cepat)
  if not ANTI_LAG then return end
  if berhasil then
    lagStreak = cepat and (lagStreak + 1) or 0
    if lagStreak >= 6 and lagKali > 1 then
      lagKali = math.max(1, lagKali - 0.25)
      lagStreak = 0
      if jam() - lagTerakhirLapor > 2 then
        log("`9Koneksi membaik, delay diturunkan jadi " .. string.format("%.2f", lagKali) .. "x")
        lagTerakhirLapor = jam()
      end
    end
  else
    lagStreak = 0
    if lagKali < LAG_MAKS then
      lagKali = math.min(LAG_MAKS, lagKali + 0.5)
      log("`4Lag terdeteksi, delay dinaikkan jadi " .. string.format("%.2f", lagKali) .. "x")
      lagTerakhirLapor = jam()
    end
  end
end

local function pecah(n) -- total WL -> BGL, DL, WL
  return n // 10000, n % 10000 // 100, n % 100
end

local function teks(n)
  local b, d, w = pecah(n)
  local t = {}
  if b > 0 then t[#t + 1] = b .. " BGL" end
  if d > 0 then t[#t + 1] = d .. " DL" end
  if w > 0 then t[#t + 1] = w .. " WL" end
  return #t > 0 and table.concat(t, " ") or "0 WL"
end

local function tileSaya()
  local p = GetLocal().pos
  return math.floor((p.x + 10) / 32), math.floor((p.y + 15) / 32)
end

-- hasil: "kiri"/"kanan", x, y kalau objek ada di area; nil kalau di luar
local function sisiObj(o)
  local x = math.floor((o.pos.x + 8) / 32)
  local y = math.floor((o.pos.y + 8) / 32)
  local dx = x - tengah.x
  if dx == 0 or math.abs(dx) > LEBAR or math.abs(y - tengah.y) > TINGGI then return nil end
  return dx < 0 and "kiri" or "kanan", x, y
end

local function pasTengah() -- tengah = posisi kamu saat ini
  local x, y = tileSaya()
  tengah = { x = x, y = y }
end

---------------- DARI JAUH ----------------
local MODE_JAUH = false -- false: jalan pakai FindPath

-- beri tahu server posisi di tile (x, y) tanpa menggerakkan karakter
local function posisiServer(x, y, keKiri)
  local p = GetLocal().pos
  local sx, sy = tileSaya()
  raw({ type = 0, flags = keKiri and 48 or 32,
    x = p.x + (x - sx) * 32, y = p.y + (y - sy) * 32, px = -1, py = -1 })
end

local function pulang()
  if MODE_JAUH then
    local x, y = tileSaya()
    posisiServer(x, y, false)
  end
end

---------------- GEMS ----------------
-- CGT tidak memberi jumlah tumpukan, jadi jumlah dihitung dari saldo setelah diambil
local function saldoGems() return math.floor(GetPlayerInfo().gems) end

local function objekSisi(cocok, sisi, baris)
  local daftar = {}
  for _, o in pairs(daftarObjek()) do
    if cocok(o.id) then
      local s, x, y = sisiObj(o)
      if s == sisi and (not baris or y == baris) and not (posTax and x == posTax.x and y == posTax.y) then
        daftar[#daftar + 1] = { obj = o, x = x, y = y }
      end
    end
  end
  return daftar
end

local function isGems(id) return id == GEMS end
local function isLock(id) return NILAI[id] ~= nil end

---------------- LOCK ----------------
local function pakai(id) -- 1 DL -> 100 WL, 1 BGL -> 100 DL, 100 WL -> 1 DL
  raw({ type = 10, value = id })
  Sleep(jeda())
end

local function siapkan(b, d, w) -- pecah lock kalau pecahannya kurang
  if punya(DL) < d and punya(BGL) > b then pakai(BGL) end
  if punya(WL) < w then
    if punya(DL) <= d and punya(BGL) > b then pakai(BGL) end
    if punya(DL) > d then pakai(DL) end
  end
  return punya(BGL) >= b and punya(DL) >= d and punya(WL) >= w
end

-- gabungkan tiap 100 DL jadi 1 BGL, berhenti sendiri kalau DL kurang dari 100
local function konversiDLkeBGL()
  local sebelumBGL = punya(BGL)
  if punya(DL) < 100 then
    return log("`9DL kurang dari 100 (sekarang " .. punya(DL) .. "), tidak ada yang dikonversi.")
  end
  local gagalBerturut = 0
  while punya(DL) >= 100 do
    local sebelumDL = punya(DL)
    pakai(DL)
    if punya(DL) < sebelumDL then
      lapor(true, true)
      gagalBerturut = 0
    else
      lapor(false)
      gagalBerturut = gagalBerturut + 1
      if gagalBerturut >= 2 then
        log("`4Konversi berhenti, server tidak merespons.")
        break
      end
    end
  end
  local jadiBGL = punya(BGL) - sebelumBGL
  if jadiBGL > 0 then
    log("`2Konversi selesai: " .. jadiBGL .. " BGL baru (dari " .. (jadiBGL * 100) .. " DL).")
  end
end

---------------- GERAK ----------------
local function jalan(x, y)
  local sx, sy = tileSaya()
  if sx == x and sy == y then return true end
  if not CheckPath(x, y) then return false end
  FindPath(x, y)
  local maks = cobaMaks(20)
  for i = 1, maks do -- cek tiap "gerak()" ms, lanjut begitu sampai
    Sleep(gerak())
    sx, sy = tileSaya()
    if sx == x and sy == y then
      lapor(true, i <= maks // 4)
      return true
    end
  end
  lapor(false)
  return false
end

local function hadap(keKiri)
  local p = GetLocal().pos
  raw({ type = 0, flags = keKiri and 48 or 32, x = p.x, y = p.y, px = -1, py = -1 })
  Sleep(60)
end

-- kalau tile bet berisi blok (display box), titik drop digeser 1 tile ke arah pemain
-- arah: -1 = pemain kiri, 1 = pemain kanan
local function titikDrop(t, arah)
  if tileDi(t.x, t.y).fg ~= 0 then return { x = t.x + arah, y = t.y } end
  return t
end

-- berdiri di sebelah titik drop. hasil: true = hadap kiri, false = hadap kanan, nil = gagal
local function dekati(t, arah)
  if jalan(t.x - arah, t.y) then return arah < 0 end
  if jalan(t.x + arah, t.y) then return arah > 0 end
end

local function ambilObjek(o)
  raw({ type = 11, value = o.oid, x = o.pos.x, y = o.pos.y,
    px = math.floor(o.pos.x), py = math.floor(o.pos.y) })
end

---------------- DROP ----------------
-- minta dialog drop ke server, dijawab oleh hook OnVariant. hasil: jumlah yang keluar
local function drop(id, jumlah, keKiri, dari)
  local sebelum = punya(id)
  local minta = { jumlah = jumlah, keKiri = keKiri, dari = dari }
  mintaDrop = minta
  SendPacket(2, "action|drop\n|itemID|" .. id .. "\n")
  local maks = cobaMaks(30) -- tunggu maksimal ~3 detik (lebih lama kalau lag)
  local keluarCepat = false
  for i = 1, maks do
    Sleep(skalaMs(100))
    if punya(id) <= sebelum - jumlah then
      keluarCepat = i <= maks // 4
      break
    end
  end
  lapor(minta.dijawab or false, keluarCepat)
  if not minta.dijawab then log("`4Server tidak membuka dialog drop.") end
  mintaDrop = nil
  return sebelum - punya(id)
end

local function jawabDrop(var)
  local dlg = var[1]
  if not dlg:lower():find("drop") then return false end
  local nama = dlg:match("end_dialog|([^|\n]+)")
  local kolom = dlg:match("add_text_input|([^|\n]+)")
  if not (nama and kolom) then
    log("Dialog tidak dikenal: " .. dlg:gsub("\n", " / "))
    return false
  end
  local balas = "action|dialog_return\ndialog_name|" .. nama .. "\n"
  for k, v in dlg:gmatch("embed_data|([^|\n]+)|([^\n]*)") do
    balas = balas .. k .. "|" .. v .. "\n"
  end
  balas = balas .. kolom .. "|" .. mintaDrop.jumlah .. "\n"
  if mintaDrop.dari then -- kirim posisi lagi tepat sebelum drop
    posisiServer(mintaDrop.dari.x, mintaDrop.dari.y, mintaDrop.keKiri)
  else
    local x, y = tileSaya()
    posisiServer(x, y, mintaDrop.keKiri)
  end
  SendPacket(2, balas)
  mintaDrop.dijawab = true
  mintaDrop = nil
  return true -- dialog tidak perlu tampil di layar
end

local function onVariant(var)
  if mintaDrop and var[0] == "OnDialogRequest" then return jawabDrop(var) end
  if not BLOCK_SDB then return false end
  if var[0] == "OnSDBroadcast" then return true end
  if var[0] == "OnConsoleMessage" then
    local s = tostring(var[1]):gsub("`.", ""):lower()
    -- chat pemain biasa (ada "<nama>") tidak ikut diblokir
    if not s:find("<", 1, true) and s:find("super[%s%-]*duper[%s%-]*broadcast") then
      return true
    end
  end
  return false
end

---------------- BET ----------------
local function cariBet() -- hanya jumlah tumpukan lock per sisi
  return { kiri = #objekSisi(isLock, "kiri"), kanan = #objekSisi(isLock, "kanan") }
end

-- datangi & ambil semua objek, hasil: kenaikan nilai menurut fungsi "baca"
local function kumpulkan(daftar, baca)
  local awal = baca()
  for _, g in ipairs(daftar) do
    local sebelum = baca()
    if MODE_JAUH then
      posisiServer(g.x, g.y, false)
      Sleep(skalaMs(150))
      ambilObjek(g.obj)
      Sleep(skalaMs(300))
      if baca() == sebelum then -- coba nomor objek sebelahnya
        ambilObjek({ oid = g.obj.oid - 1, pos = g.obj.pos })
        Sleep(skalaMs(300))
      end
    elseif jalan(g.x, g.y) then
      Sleep(skalaMs(100))
      ambilObjek(g.obj)
      Sleep(skalaMs(100))
      for _ = 1, 5 do -- tunggu saldo berubah, maksimal 500ms
        if baca() > sebelum then break end
        Sleep(skalaMs(100))
      end
    end
    if baca() > sebelum then
      if not GetObjectList then lantai[g.obj.oid] = nil end
    else
      log("`4Item di (" .. g.x .. ", " .. g.y .. ") tidak terambil. Coba MODE JAUH off.")
    end
  end
  pulang()
  Sleep(skalaMs(500))
  return baca() - awal
end

local masuk = { kiri = 0, kanan = 0, tile = {} }

local function ambilBet()
  if ronde then return true end
  local ada = cariBet()
  if ada.kiri + ada.kanan == 0 and masuk.kiri + masuk.kanan == 0 then
    log("`4Tidak ada lock tercatat. Lock harus di-drop SETELAH script jalan.")
    return false
  end
  for _, sisi in ipairs({ "kiri", "kanan" }) do
    local daftar = objekSisi(isLock, sisi)
    if #daftar > 0 then
      if punya(WL) >= 100 then pakai(WL) end
      masuk.tile[sisi] = { x = daftar[1].x, y = daftar[1].y }
      masuk[sisi] = masuk[sisi] + kumpulkan(daftar, nilaiTas)
      jalan(tengah.x, tengah.y)
    end
  end
  if masuk.kiri ~= masuk.kanan or masuk.kiri == 0 then
    umum("`4Bet tidak sama! `wKiri " .. teks(masuk.kiri) .. " / Kanan " .. teks(masuk.kanan))
    log("`9Suruh tambah lalu TAKE BET lagi, atau kembalikan manual lalu /reset.")
    return false
  end
  local total = masuk.kiri + masuk.kanan
  ronde = { total = total, masuk = total, tile = masuk.tile }
  masuk = { kiri = 0, kanan = 0, tile = {} }
  umum("Bet masuk: " .. teks(total // 2) .. " vs " .. teks(total // 2))
  return true
end

---------------- CHANDELIER ----------------
local function taruh(x, y) -- pasang dari posisi sekarang, tanpa jalan
  local p = GetLocal().pos
  raw({ type = 3, value = CHAND, x = p.x, y = p.y, px = x, py = y })
end

local function terpasang(t) return tileDi(t.x, t.y).fg == CHAND end

local function tungguChand(t) -- lanjut begitu chand muncul
  local maks = cobaMaks(10)
  for i = 1, maks do
    Sleep(gerak())
    if terpasang(t) then
      lapor(true, i <= maks // 3)
      return true
    end
  end
  lapor(false)
  return false
end

local function jumlahPos()
  return (posChand[1] and 1 or 0) + (posChand[2] and 1 or 0)
end

local function setChand(n) -- simpan tile tempat kamu berdiri
  if sibuk then return log("Masih proses...") end
  local x, y = tileSaya()
  local lain = posChand[3 - n]
  if lain and lain.x == x and lain.y == y then
    return log("`4Tile ini sudah dipakai chand " .. (3 - n) .. ", pindah dulu.")
  end
  posChand[n] = { x = x, y = y }
  log("`2Chand " .. n .. " tersimpan di (" .. x .. ", " .. y .. ").")
  local fg = tileDi(x, y).fg
  if fg ~= 0 and fg ~= CHAND then log("`9Tile ini berisi blok lain, chand tidak bisa dipasang di situ.") end
end

local function pasangChand()
  if jumlahPos() == 0 then return log("Belum ada posisi. Tekan SET CHAND 1 dan 2 dulu.") end
  local ax, ay = tileSaya()
  -- jangan jalan kalau masih ada bet di lantai, nanti terambil tanpa dihitung
  local bolehJalan = true
  if MODE_JAUH then bolehJalan = false end
  if not MODE_JAUH and tengah and not ronde then
    local total = cariBet()
    bolehJalan = total.kiri + total.kanan == 0
  end
  local jadi = 0
  for n = 1, 2 do
    local t = posChand[n]
    if t and tileDi(t.x, t.y).fg == 0 then
      if punya(CHAND) < 1 then
        log("`4Chandelier (ID " .. CHAND .. ") habis. Kalau masih ada, coba /idchand")
        break
      end
      taruh(t.x, t.y) -- coba dari posisi sekarang
      if not tungguChand(t) and bolehJalan then -- dekati tile-nya, lalu coba lagi
        for _, g in ipairs({ { -1, 0 }, { 1, 0 }, { 0, 1 }, { 0, -1 } }) do
          if jalan(t.x + g[1], t.y + g[2]) then
            taruh(t.x, t.y)
            if tungguChand(t) then break end
          end
        end
      end
    end
    if t and terpasang(t) then jadi = jadi + 1 end
  end
  jalan(ax, ay)
  log("Chand terpasang " .. jadi .. "/" .. jumlahPos())
  if not MODE_JAUH and not bolehJalan and jadi < jumlahPos() then log("`9Tekan TAKE BET dulu, baru PUT CHAND.") end
end

local function hapusChand()
  posChand = {}
  log("Posisi chand dihapus.")
end

local function setTax() -- simpan tile tempat kamu berdiri
  local x, y = tileSaya()
  posTax = { x = x, y = y }
  log("`2Tax tersimpan di (" .. x .. ", " .. y .. ").")
end

local function idChand()
  modeIdChand = true
  log("Sekarang pasang 1 chandelier secara manual.")
end

local function ambil()
  if pemenang then return log("Pemenang belum dibayar, ketik /bayar") end
  if ronde and ronde.masuk >= ronde.total then
    return log("Bet sudah diambil. (/reset untuk batal)")
  end
  pasTengah()
  if #objekSisi(isGems, "kiri") + #objekSisi(isGems, "kanan") > 0 then
    log("`9Ada gems lama di lantai, ambil dulu (TAKE GEMS) supaya tidak ikut dihitung.")
  end
  if ambilBet() and AUTO_CHAND and jumlahPos() > 0 then pasangChand() end
end

---------------- TAKE GEMS ----------------
local function takeGems()
  if not ronde and masuk.kiri + masuk.kanan == 0 then pasTengah() end
  for _, sisi in ipairs({ "kiri", "kanan" }) do
    kumpulkan(objekSisi(isGems, sisi), saldoGems)
    jalan(tengah.x, tengah.y)
  end
end

---------------- BAYAR ----------------
-- drop sejumlah WL (dipecah jadi BGL/DL/WL) ke sebuah titik
local function serahkan(t, arah, kunci)
  -- tax tepat di tile SET TAX, bayaran pemain digeser kalau tile bet berisi blok
  local titik = kunci == "sisaTax" and t or titikDrop(t, arah)
  local keKiri, dari = arah < 0, nil
  if MODE_JAUH then
    dari = { x = titik.x - arah, y = titik.y }
  else
    keKiri = dekati(titik, arah)
    if keKiri == nil then
      log("`4Gagal jalan ke titik drop, lalu /bayar")
      return false
    end
  end
  local b, d, w = pecah(ronde[kunci])
  if not siapkan(b, d, w) then
    log("`4Pecahan lock kurang untuk " .. teks(ronde[kunci]) .. ", lalu /bayar")
    return false
  end
  for _, x in ipairs({ { BGL, b, 10000 }, { DL, d, 100 }, { WL, w, 1 } }) do
    local id, jumlah, nilai = table.unpack(x)
    if jumlah > 0 then
      if dari then posisiServer(dari.x, dari.y, keKiri) Sleep(skalaMs(150)) else hadap(keKiri) end
      local keluar = drop(id, jumlah, keKiri, dari)
      pulang()
      ronde[kunci] = ronde[kunci] - keluar * nilai
      if keluar < jumlah then
        log("`4Drop gagal, baca pesan di atas, lalu /bayar")
        return false
      end
      Sleep(jeda())
    end
  end
  return true
end

local function bayar()
  if not pemenang then return log("Belum ada pemenang.") end
  if not ambilBet() then
    if not ronde then pemenang = nil else log("Ketik /bayar untuk lanjut") end
    return
  end
  if not ronde.sisa then
    ronde.hadiah = ronde.total - ronde.total * TAX // 100 -- tax dibulatkan ke bawah
    ronde.sisa = ronde.hadiah
    ronde.sisaTax = ronde.total - ronde.hadiah
  end
  if ronde.sisa > 0 then
    local arah = pemenang == "kiri" and -1 or 1
    if not serahkan(ronde.tile[pemenang], arah, "sisa") then pulang() return end
    umum("`2" .. pemenang:upper() .. " `wdibayar " .. teks(ronde.hadiah) .. " (tax " .. TAX .. "%)")
  end
  if ronde.sisaTax > 0 then
    if not posTax then
      log("`9Posisi tax belum diset, tax " .. teks(ronde.sisaTax) .. " tetap di tas.")
    else
      local arah = tileDi(posTax.x - 1, posTax.y).fg == 0 and 1 or -1
      if not serahkan(posTax, arah, "sisaTax") then pulang() return end
      log("Tax sudah di-drop.")
    end
  end
  ronde, pemenang = nil, nil
end

---------------- CEK ----------------
local function menang(a, b)
  if a == b then return "seri" end
  if a > MAKS and b > MAKS then -- dua-duanya lewat: paling kecil menang
    return a < b and "kiri" or "kanan"
  end
  if a > MAKS then return "kanan" end
  if b > MAKS then return "kiri" end
  if (a > b) == (MODE == "tinggi") then return "kiri" end
  return "kanan"
end

local function cek(baris)
  if pemenang then return log("Pemenang sudah " .. pemenang:upper() .. ", ketik /bayar (atau /reset)") end
  if not ronde then return log("`4TAKE BET dulu, baru CEK GEMS.") end
  local n, m
  repeat -- tunggu gems selesai jatuh
    n = #objekSisi(isGems, "kiri", baris) + #objekSisi(isGems, "kanan", baris)
    Sleep(skalaMs(1000))
    m = #objekSisi(isGems, "kiri", baris) + #objekSisi(isGems, "kanan", baris)
  until n == m
  if m == 0 then return log("`4Tidak ada gems tercatat. Pecah chand setelah script jalan.") end

  local a = kumpulkan(objekSisi(isGems, "kiri", baris), saldoGems)
  jalan(tengah.x, tengah.y)
  local b = kumpulkan(objekSisi(isGems, "kanan", baris), saldoGems)
  jalan(tengah.x, tengah.y)
  if a + b == 0 then return log("`4Saldo gems tidak bertambah, gems tidak terambil.") end

  local w = menang(a, b)
  local hasil = "`2" .. w:upper() .. " WIN"
  if w == "seri" then hasil = "`9SERI" end
  umum("(gems) " .. (w == "kiri" and "`2" or "`w") .. "Kiri:" .. a .. " " ..
    (w == "kanan" and "`2" or "`w") .. "Kanan:" .. b .. " `w= " .. hasil)

  if w == "seri" then return log("Tidak ada drop, silakan ulang.") end
  pemenang = w
  if not AUTO_DROP then return log("Ketik /bayar") end
  Sleep(jeda())
  bayar()
end

---------------- KONTROL ----------------
-- CGT tidak bisa menjalankan thread dari hook, jadi aksi diantre ke loop utama
local antrian

local function jalankan(fn, arg)
  if sibuk then return log("Masih proses...") end
  sibuk = true
  antrian = { fn = fn, arg = arg }
end

local function reset()
  if sibuk then return log("Masih proses...") end
  if ronde then log("`9Bet " .. teks(ronde.sisa or ronde.masuk) .. " dibatalkan, kembalikan manual.") end
  if masuk.kiri + masuk.kanan > 0 then
    log("`9Kembalikan: Kiri " .. teks(masuk.kiri) .. " / Kanan " .. teks(masuk.kanan))
  end
  ronde, pemenang, masuk = nil, nil, { kiri = 0, kanan = 0, tile = {} }
  log("Reset. Ronde dihapus.")
end

local function toggleSDB()
  BLOCK_SDB = not BLOCK_SDB
  log("Block SDB " .. (BLOCK_SDB and "`2ON" or "`4OFF"))
end

local AKSI = {
  ambil    = function() jalankan(ambil) end,
  chand    = function() jalankan(pasangChand) end,
  set1     = function() setChand(1) end,
  set2     = function() setChand(2) end,
  hapuschand = hapusChand,
  settax   = setTax,
  idchand  = idChand,
  cek      = function() jalankan(cek) end,
  gems     = function() jalankan(takeGems) end,
  bayar    = function() jalankan(bayar) end,
  blocksdb = toggleSDB,
  reset    = reset,
  wr       = function()
    wrenchAktif = not wrenchAktif
    log("Wrench cek " .. (wrenchAktif and "`2ON" or "`4OFF"))
  end,
  antilag  = function()
    ANTI_LAG = not ANTI_LAG
    if not ANTI_LAG then lagKali, lagStreak = 1.0, 0 end
    log("Anti Lag " .. (ANTI_LAG and "`2ON" or "`4OFF") .. ", delay " .. string.format("%.2f", lagKali) .. "x")
  end,
  convert  = function() jalankan(konversiDLkeBGL) end,
  tag      = function()
    pakaiTag = not pakaiTag
    log("Tag chat " .. (pakaiTag and "`2ON" or "`4OFF"))
  end,
  jauh     = function()
    if sibuk then return log("Masih proses...") end
    MODE_JAUH = not MODE_JAUH
    log("Mode jauh " .. (MODE_JAUH and "`2ON" or "`4OFF"))
  end,
  cekapi   = function()
    local g, l = 0, 0
    for _, o in pairs(daftarObjek()) do
      if o.id == GEMS then g = g + 1 elseif NILAI[o.id] then l = l + 1 end
    end
    log("Tumpukan tercatat: gems " .. g .. ", lock " .. l)
    log("Saldo gems: " .. saldoGems())
  end,
}

---------------- HOOK ----------------
local function onPacket(_, str)
  local isi = str:match("action|input.-text|([^\n]*)")
  if not isi or isi == "" then return false end
  if isi:sub(1, 1) == "/" then
    local c = isi:match("^/(%w+)%s*$")
    local fn = c and AKSI[c:lower()]
    if not fn then return false end -- perintah lain tetap ke server
    fn()
    return true
  end
  if not pakaiTag or isi:find(TAG, 1, true) then return false end
  kirim(TAG .. isi)
  return true
end

local function onRaw(pkt)
  if pkt.type ~= 3 then return false end
  if wrenchAktif and tileDi(pkt.px, pkt.py).fg == TELEPON then
    jalankan(konversiDLkeBGL) -- pukul telepon: auto convert DL -> BGL
    return true
  end
  if pkt.value ~= WRENCH then
    if modeIdChand and pkt.value ~= 18 then -- 18 = pukul
      CHAND, modeIdChand = pkt.value, false
      log("`2ID chand tersimpan: " .. CHAND)
    end
    return false
  end
  if not wrenchAktif then return false end
  if tileDi(pkt.px, pkt.py).fg == 0 then
    jalankan(konversiDLkeBGL) -- wrench di tile kosong: auto convert DL -> BGL
    return true
  end
  jalankan(cek, PER_BARIS and pkt.py or nil)
  return true
end

---------------- MENU ----------------
local TOMBOL_UI = {
  { "set1", "SET CHAND 1" }, { "set2", "SET CHAND 2" }, { "settax", "SET TAX" },
  { "ambil", "1. TAKE BET" }, { "chand", "2. PUT CHAND" }, { "cek", "3. CEK GEMS" },
  { "bayar", "4. BAYAR" }, { "gems", "TAKE GEMS" }, { "convert", "CONVERT DL > BGL" },
  { "blocksdb", "BLOCK SDB" }, { "antilag", "ANTI LAG" }, { "wr", "WRENCH CEK" },
  { "hapuschand", "HAPUS CHAND" }, { "reset", "RESET" }, { "cekapi", "CEK API" }, { "jauh", "MODE JAUH" },
}

local function posisi(t) return t and (t.x .. "," .. t.y) or "-" end

local function segarkan()
  UI.Set("bet", { text = "Bet: " .. (ronde and teks(ronde.total) or "-") ..
    " | " .. (sibuk and "proses..." or pemenang and ("menang " .. pemenang) or "siap") })
  UI.Set("jauh", { text = "MODE JAUH : " .. (MODE_JAUH and "ON" or "OFF") })
  UI.Set("pos", { text = "Chand1: " .. posisi(posChand[1]) .. "  Chand2: " .. posisi(posChand[2]) ..
    "  Tax: " .. posisi(posTax) })
end

local function buatMenu()
  UI.Clear()
  UI.Window("ze", { title = "ZeProxy" })
  UI.Text("bet", { parent = "ze", text = "Bet: -" })
  UI.Text("pos", { parent = "ze", text = "Chand: -" })
  for _, b in ipairs(TOMBOL_UI) do
    UI.Button(b[1], { parent = "ze", text = b[2] })
  end
end

local function onUI(id, event)
  if event == "click" and AKSI[id] then
    AKSI[id]()
    segarkan()
  end
end

buatMenu()
AddHook("OnSendPacket", "ze_packet", onPacket)
AddHook("OnSendPacketRaw", "ze_raw", onRaw)
AddHook("OnVariant", "ze_variant", onVariant)
AddHook("ProcessTankUpdatePacket", "ze_tank", onTank)
AddHook("OnWorldChanged", "ze_world", function() lantai = {} end)
AddHook("OnUI", "ze_ui", onUI)

pasTengah()
log("`2Siap!`w Set chand dulu, lalu TAKE BET.")

while true do
  if antrian then
    local a = antrian
    antrian = nil
    segarkan()
    local ok, err = pcall(a.fn, a.arg)
    sibuk = false
    if not ok then log("`4Error: " .. tostring(err)) end
  end
  segarkan()
  Sleep(100)
end
