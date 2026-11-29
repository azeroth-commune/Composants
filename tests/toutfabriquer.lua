-- La prochaine fabrication dans wow-ui-sim : le bouton d'action en bas de la grande vue, sa case cerclée (Fabriquer.lua).
-- ponytail: ce fichier passe après projet.lua exprès : au-delà de 5 s d'horloge simulée, le relevé du socle (scanAll) tourne
-- avec les données du simulateur et le test des Besoins de projet.lua ne trouve plus sa case ; le rendre robuste si un autre
-- test doit faire avancer l'horloge avant lui.
local function ecouler(s) -- horloge manuelle du simulateur : les minuteries programmées partent
    pcall(A_Admin.SetManualClock, GetTime())
    A_Admin.AdvanceTime(s)
end

-- Le bouton d'action en Fabriquer : la prochaine fabrication, sa case cerclée. 4 barres d'étain à fondre (Fonte de l'étain,
-- réserve du socle), 4 minerais en sac ; les sacs, le métier ouvert et les réponses de C_TradeSkillUI sont ceux du test.
test("le bouton d'action : la prochaine fabrication, une ou tout, sa fenêtre, l'avancement, hors combat", function()
    if not ProfessionsFrame then C_AddOns.LoadAddOn("Blizzard_Professions") end
    local T, garde, lance = C_TradeSkillUI, {}, {}
    local metier, combat, sacs = nil, false, { [2771] = 4 }
    local faux = {
        GetBaseProfessionInfo = function() return { professionName = metier or "", skillLevel = 1, maxSkillLevel = 75 } end,
        IsTradeSkillLinked = function() return false end,
        IsTradeSkillGuild = function() return false end,
        IsNPCCrafting = function() return false end,
        GetRecipeInfo = function(k) return { recipeID = k, learned = k == 3304 } end, -- le relevé du socle la note, comme en jeu
        GetCraftableCount = function(k) return k == 3304 and (sacs[2771] or 0) or 0 end,
        GetRecipeRequirements = function() return {} end,
        CraftRecipe = function(k, n) lance[#lance + 1] = { k, n } end,
    }
    for n, fn in pairs(faux) do garde[n], T[n] = T[n], fn end
    local G = { InCombatLockdown = InCombatLockdown, Conteneurs = AzerothCommune.Conteneurs, GetItemCount = C_Item.GetItemCount,
        unlearned = ComposantsDB.options.unlearned, GetProfessions = GetProfessions, GetProfessionInfo = GetProfessionInfo }
    InCombatLockdown = function() return combat end
    AzerothCommune.Conteneurs = function(garder)
        local items = {}
        for id, n in pairs(sacs) do items[#items + 1] = { id = id, count = n } end
        return garder("Backpack") and { b = { items = items } } or {}
    end
    C_Item.GetItemCount = function(id) return sacs[id] or 0 end
    ComposantsDB.options.unlearned = true
    -- Le relevé du socle (5 s après la connexion, puis chaque minute) tombe pendant le test et noterait ces faux sacs et ce
    -- faux métier sur la fiche du perso et dans ses lots : rendus tels quels.
    local function copie(t) if type(t) ~= "table" then return t end local c = {} for k, v in pairs(t) do c[k] = copie(v) end return c end
    local moi = UnitGUID("player")
    local fiche, lots = copie(AzerothCommuneDB.chars[moi]), copie(AzerothCommuneDB.lots)
    -- Le personnage a le Minage (en jeu, le socle le relève dès la connexion, puis chaque minute) : celui du simulateur a
    -- d'autres métiers relevés, et sans le Minage ce serait la Lettre du projet.
    AzerothCommuneDB.chars[moi].professions = { { name = "Minage", rank = 1, max = 75 } }
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Minage", nil, 1, 75 end
    local p = Composants.NouveauProjet({ name = "Barres d'étain", lines = { { id = 3576, qty = 4 } } })
    local function fonte(n) for _ = 1, n do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304) end end
    -- La case d'un objet dans l'arbre, et une ligne de texte du dessin (la ligne du projet).
    local function caseDe(id)
        local function chercher(f)
            for _, c in ipairs({ f:GetChildren() }) do
                if c.node and c.node.id == id and c:IsShown() then return c end
                local r = chercher(c)
                if r then return r end
            end
        end
        return chercher(ComposantsFrame)
    end
    local function enBas(b) -- en bas à droite de la grande vue, sous l'arbre, à gauche de la poignée
        return b:GetParent() == ComposantsFrame and b:GetBottom() - ComposantsFrame:GetBottom() < 20
            and ComposantsFrame:GetRight() - b:GetRight() < 40
    end
    local function cerclee(c) return c.contour ~= nil and c.contour[1]:IsShown() end
    local function ligne(content, motif)
        for _, r in ipairs({ content:GetRegions() }) do
            if r.GetText and r:IsShown() and (r:GetText() or ""):find(motif) then return r end
        end
    end
    -- Le bouton du fil « Fabriquer » de la grande vue (la prochaine fabrication n'est proposée qu'en Fabriquer).
    local function filFabriquer()
        for _, c in ipairs({ ComposantsFrame:GetChildren() }) do
            if c:GetObjectType() == "Button" and ((c:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) == "Fabriquer" then return c end
        end
    end
    local ok, err = pcall(function()
        Composants.Ouvrir(p.id)
        ecouler(1)
        assertTrue(not (ComposantsToutFabriquer and ComposantsToutFabriquer:IsShown()), "en Préparer : pas de prochaine fabrication")
        filFabriquer():Click()
        ecouler(1)
        local b = ComposantsToutFabriquer
        assertNotNil(b, "le bouton de la prochaine fabrication")
        local barre = caseDe(3576)
        assertNotNil(barre, "la case Barre d'étain")
        assertTrue(b:IsVisible() and enBas(b), "visible, en bas de la grande vue")
        assertTrue(cerclee(barre), "la case de la prochaine fabrication se distingue : cerclée")
        local content, scroll = barre:GetParent(), barre:GetParent():GetParent()
        assertNotNil(ligne(content, "^Projet · rien à acheter"), "le minerai en sac : « rien à acheter », pas « 0 »")
        assertTrue(ComposantsFrame.status:GetBottom() - ComposantsFrame:GetBottom() < 20, "la barre d'état en bas")
        assertTrue(ComposantsFrame.status:GetRight() <= b:GetLeft(), "la barre d'état ne passe pas sous le bouton")
        -- Aucune fenêtre de métier : le bouton le dit, sa macro ouvre le Minage.
        assertEquals("Ouvre Minage", b:GetText())
        assertTrue(b:IsEnabled(), "Ouvre : cliquable")
        assertEquals("macro", b:GetAttribute("type"))
        assertEquals("/cast Minage", b:GetAttribute("macrotext"))
        -- Molette : le dessin zoome, le bouton reste en bas, la case reste cerclée.
        scroll:GetScript("OnMouseWheel")(scroll, 1)
        scroll:GetScript("OnMouseWheel")(scroll, 1)
        assertTrue(enBas(b) and cerclee(barre), "zoomé : le bouton en bas, la case cerclée")
        -- Le Minage ouvert : clic = une fabrication.
        metier = "Minage"
        ProfessionsFrame:Show()
        FireEvent("TRADE_SKILL_SHOW")
        ecouler(1)
        assertTrue(b:GetText():find(" ×4$") ~= nil, "la barre d'étain, 4 à faire : " .. b:GetText())
        assertNil(b:GetAttribute("type"), "plus de macro")
        b:Click("LeftButton")
        assertEquals(1, #lance)
        assertEquals(3304, lance[1][1]); assertEquals(1, lance[1][2], "clic : une")
        assertTrue(b:GetText():find(" 0/1…$") ~= nil, b:GetText())
        fonte(1)
        ecouler(1)
        assertTrue(b:GetText():find(" ×4$") ~= nil, "finie (le test ne change pas les sacs) : de nouveau prête, " .. b:GetText())
        -- Clic droit : tout ce que les sacs permettent.
        b:Click("RightButton")
        assertEquals(2, #lance)
        assertEquals(3304, lance[2][1]); assertEquals(4, lance[2][2], "clic droit : les 4")
        -- En cours : l'avancement sur le bouton et sur la case, et pas de second clic.
        assertTrue(b:GetText():find(" 0/4…$") ~= nil, b:GetText())
        assertTrue(not b:IsEnabled(), "en cours : grisé")
        b:Click("LeftButton")
        assertEquals(2, #lance, "pas de second lancement")
        fonte(2)
        ecouler(1)
        assertTrue(b:GetText():find(" 2/4…$") ~= nil, b:GetText())
        -- La barre de la case, pas une barre à lui : la part « à fabriquer » en 4 crans, 2 pleins (couleur du stock).
        assertNil(b.fill, "le bouton : son texte et son action, sans barre")
        local function rempli() return barre.cran:IsShown() and barre.cran:GetWidth() / barre.cranW or 0 end
        local w = rempli()
        assertTrue(w > 0.45 and w < 0.55, "2 crans sur 4 : " .. w * 4)
        local seps = 0
        for _, s in ipairs(barre.seps) do if s:IsShown() then seps = seps + 1 end end
        assertEquals(3, seps, "4 crans")
        local x = (barre.seps[2]:GetLeft() - barre.cran:GetLeft()) / barre.cranW
        assertTrue(x > 0.45 and x < 0.55, "la 2e séparation au milieu : " .. x)
        -- L'incantation du jeu à moitié : le 3e cran à moitié (2,5 sur 4), image après image.
        local uci, secret = UnitCastingInfo, issecretvalue
        local cast = function() local t = GetTime() * 1000 return "Fonte", "", nil, t - 1000, t + 1000, true, 7, false, 3304 end
        UnitCastingInfo = cast
        barre:GetScript("OnUpdate")(barre, 0.016)
        w = rempli()
        UnitCastingInfo = uci
        assertTrue(w > 0.6 and w < 0.65, "cran en cours à moitié : " .. w * 4)
        -- Secrète : le cran attend la fin de l'incantation, sans erreur.
        UnitCastingInfo, issecretvalue = cast, function() return true end
        local okSecret, errSecret = pcall(barre:GetScript("OnUpdate"), barre, 0.016)
        w = rempli()
        UnitCastingInfo, issecretvalue = uci, secret
        assertTrue(okSecret, tostring(errSecret))
        assertTrue(w > 0.45 and w < 0.55, "secrète : 2 crans pleins, " .. w * 4)
        -- Le compte à rebours, une fois par seconde : 2 fontes restantes × 3 s (Fonte de l'étain), moins la moitié de
        -- l'incantation en cours, sur la case et sur la ligne du projet (le test ne change pas les sacs : 4 fontes, 12 s).
        assertTrue(barre.sub:GetText():find("reste 6 s", 1, true) ~= nil, barre.sub:GetText())
        UnitCastingInfo = cast
        barre:GetScript("OnUpdate")(barre, 0.5)
        assertTrue(barre.sub:GetText():find("reste 6 s", 1, true) ~= nil, "pas avant la seconde : " .. barre.sub:GetText())
        barre:GetScript("OnUpdate")(barre, 0.5)
        UnitCastingInfo = uci
        assertTrue(barre.sub:GetText():find("reste 5 s", 1, true) ~= nil, barre.sub:GetText())
        assertNotNil(ligne(content, "^Projet · .* · 11 s de fabrication"), "la ligne du projet suit")
        -- Les 4 fondues : les barres dans les sacs, tout est fait ; ça se lit sur la ligne du projet.
        sacs = { [3576] = 4 }
        fonte(2)
        FireEvent("BAG_UPDATE_DELAYED")
        ecouler(1)
        assertTrue(not b:IsShown(), "fini : plus de prochaine fabrication")
        assertNotNil(ligne(content, "Tout est fabriqué"), "« Tout est fabriqué » sur la ligne du projet")
        assertEquals("fini", p.phase, "phase Fini")
        assertTrue(ComposantsFrame.clore:IsVisible() and not ComposantsFrame.lancerB:IsVisible(), "Fini : « Clore », seul")
        -- Fini est gardé (des barres vendues ne rouvrent rien) ; le fil ramène en Fabriquer, le bouton revient.
        sacs = { [2771] = 4 }
        FireEvent("BAG_UPDATE_DELAYED")
        ecouler(1)
        assertEquals("fini", p.phase, "Fini gardé")
        assertTrue(not b:IsShown(), "Fini : pas d'action")
        filFabriquer():Click()
        ecouler(1)
        assertTrue(b:IsShown() and enBas(b) and cerclee(caseDe(3576)), "de retour en bas, la case cerclée")
        assertTrue(not ComposantsFrame.clore:IsVisible(), "Fabriquer : pas de « Clore »")
        b:Click("RightButton")
        assertTrue(b:GetText():find(" 0/4…$") ~= nil, b:GetText())
        FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "fonte", 3304)
        ecouler(1)
        assertTrue(b:GetText():find(" ×4$") ~= nil, "interrompue : de nouveau prête, " .. b:GetText())
        -- Combat : le bouton quitte l'arbre juste avant le verrou ; rien d'écrit pendant, molette libre ; tout revient à la sortie.
        FireEvent("PLAYER_REGEN_DISABLED")
        combat = true
        assertTrue(not b:IsShown() and b:GetParent() == UIParent, "en combat : hors de la fenêtre")
        metier = nil
        ProfessionsFrame:Hide()
        FireEvent("TRADE_SKILL_CLOSE")
        ecouler(1)
        scroll:GetScript("OnMouseWheel")(scroll, -1)
        assertTrue(not b:IsShown(), "en combat : toujours hors de la fenêtre")
        assertNil(b:GetAttribute("type"), "en combat : aucun attribut écrit")
        combat = false
        FireEvent("PLAYER_REGEN_ENABLED")
        ecouler(1)
        barre = caseDe(3576)
        assertTrue(b:IsVisible() and enBas(b), "de retour en bas de la fenêtre")
        assertEquals("Ouvre Minage", b:GetText())
        assertEquals("/cast Minage", b:GetAttribute("macrotext"))
        -- Sans composants : le bouton dit ce qui manque, grisé.
        sacs = {}
        FireEvent("BAG_UPDATE_DELAYED")
        ecouler(1)
        assertTrue(b:GetText():find("^Il manque ") ~= nil, b:GetText())
        assertTrue(not b:IsEnabled(), "rien de possible : grisé")
        assertNil(b:GetAttribute("type"))
        assertTrue(not (ComposantsFrame.clore and ComposantsFrame.clore:IsShown()), "pas fini : rien à clore")
        assertNil(barre:GetScript("OnUpdate"), "hors fabrication : pas d'OnUpdate")
        -- Tout fabriqué : « Clore », le bouton d'action en bas, sans Maj ; le projet sort de la liste.
        sacs = { [3576] = 4 }
        FireEvent("BAG_UPDATE_DELAYED")
        ecouler(1)
        local clore = ComposantsFrame.clore
        assertTrue(clore and clore:IsVisible(), "fini : « Clore »")
        assertEquals("Clore", clore:GetText())
        assertTrue(enBas(clore), "à la place du bouton d'action")
        clore:Click("LeftButton")
        assertNil(Composants.Projet(p.id), "clos : le projet n'est plus là")
    end)
    for n in pairs(faux) do T[n] = garde[n] end
    InCombatLockdown, AzerothCommune.Conteneurs, C_Item.GetItemCount = G.InCombatLockdown, G.Conteneurs, G.GetItemCount
    GetProfessions, GetProfessionInfo = G.GetProfessions, G.GetProfessionInfo
    ComposantsDB.options.unlearned = G.unlearned
    AzerothCommuneDB.chars[moi], AzerothCommuneDB.lots = fiche, lots
    Composants.Supprimer(p.id)
    ProfessionsFrame:Hide()
    if ComposantsFrame then ComposantsFrame:Hide() end
    if not ok then error(err, 0) end
end)


-- Une ligne fabrication (une tranche de Maîtrise) compte ses fabrications faites : par le bouton d'action ou par « Créer » du
-- jeu (UNIT_SPELLCAST_SUCCEEDED), l'arbre, le bouton et les Besoins n'en demandent plus que le reste (bug du 25/11 : après
-- 4 brassards, les barres consommées revenaient dans l'arbre et le bouton disait toujours ×14).
test("une ligne fabrication compte ses fabrications faites, même lancées par le jeu", function()
    if not ProfessionsFrame then C_AddOns.LoadAddOn("Blizzard_Professions") end
    local T, garde = C_TradeSkillUI, {}
    local sacs, requis, lances = { [2771] = 4 }, {}, 0
    local faux = {
        GetBaseProfessionInfo = function() return { professionName = "Minage", skillLevel = 1, maxSkillLevel = 75 } end,
        IsTradeSkillLinked = function() return false end,
        IsTradeSkillGuild = function() return false end,
        IsNPCCrafting = function() return false end,
        GetRecipeInfo = function(k) return { recipeID = k, learned = true } end,
        GetCraftableCount = function(k) return k == 3304 and (sacs[2771] or 0) or 0 end,
        GetRecipeRequirements = function() return requis end,
        CraftRecipe = function() lances = lances + 1 end,
    }
    for n, fn in pairs(faux) do garde[n], T[n] = T[n], fn end
    local G = { Conteneurs = AzerothCommune.Conteneurs, GetItemCount = C_Item.GetItemCount, unlearned = ComposantsDB.options.unlearned }
    AzerothCommune.Conteneurs = function(garder)
        local items = {}
        for id, n in pairs(sacs) do items[#items + 1] = { id = id, count = n } end
        return garder("Backpack") and { b = { items = items } } or {}
    end
    C_Item.GetItemCount = function(id) return sacs[id] or 0 end
    ComposantsDB.options.unlearned = true
    local p = Composants.NouveauProjet({ name = "Tranche d'étain" })
    Composants.Tenir(p, "tenu par le test", { { recette = 3304, fois = 4 } })
    local function cible()
        local function chercher(f)
            for _, c in ipairs({ f:GetChildren() }) do
                if c.node and c.node.kind == "target" and c:IsShown() then return c end
                local r = chercher(c)
                if r then return r end
            end
        end
        return chercher(ComposantsFrame)
    end
    local ok, err = pcall(function()
        Composants.Ouvrir(p.id)
        ProfessionsFrame:Show()
        FireEvent("TRADE_SKILL_SHOW")
        ecouler(1)
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        assertNil(p.faites, "en Préparer : rien de compté")
        Composants.Tenir(p, nil)
        -- Fabriquer par le fil.
        for _, c in ipairs({ ComposantsFrame:GetChildren() }) do
            if c:GetObjectType() == "Button" and ((c:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) == "Fabriquer" then c:Click() break end
        end
        ecouler(1)
        assertEquals("fabriquer", p.phase)
        local b = ComposantsToutFabriquer
        assertTrue(b:IsShown() and b:GetText():find(" ×4$") ~= nil, b:GetText())
        -- Loin du fourneau (le jeu le dit) : le bouton le dit, grisé, sa bulle explique, le clic ne lance rien.
        requis = { { name = "Fourneau", met = false } }
        FireEvent("TRADE_SKILL_LIST_UPDATE")
        ecouler(1)
        assertEquals("Requiert : Fourneau", b:GetText())
        assertTrue(not b:IsEnabled(), "grisé")
        b:Click("LeftButton")
        assertEquals(0, lances, "rien de lancé")
        b:GetScript("OnEnter")(b)
        local bulle = {}
        for _, r in ipairs({ GameTooltip:GetRegions() }) do if r.GetText and r:GetText() then bulle[#bulle + 1] = r:GetText() end end
        GameTooltip:Hide()
        assertTrue(table.concat(bulle, "\n"):find("Requiert Fourneau", 1, true) ~= nil, table.concat(bulle, " / "))
        requis = {}
        FireEvent("TRADE_SKILL_LIST_UPDATE")
        ecouler(1)
        assertTrue(b:IsEnabled() and b:GetText():find(" ×4$") ~= nil, "le fourneau là : prête, " .. b:GetText())
        -- Une fonte par « Créer » du jeu : 3 à faire, l'arbre et le bouton suivent.
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        ecouler(1)
        assertEquals(1, p.faites[3304])
        assertTrue(b:GetText():find(" ×3$") ~= nil, "3 à faire : " .. b:GetText())
        assertEquals(3, cible().node.qty, "la case : 3 barres à faire")
        local sub = cible().sub:GetText()
        assertTrue(sub:find("^×4 |cff59cc731 faite|r ") ~= nil and sub:find("3 à fab.", 1, true) ~= nil, "entamée : " .. sub)
        -- Le temps de fabrication suit : 3 fontes × 3 s (Fonte de l'étain, réserve du socle).
        local projetL
        for _, r in ipairs({ cible():GetParent():GetRegions() }) do
            if r.GetText and r:IsShown() and (r:GetText() or ""):find("^Projet · ") then projetL = r:GetText() end
        end
        assertTrue(projetL and projetL:find(" · 9 s de fabrication", 1, true) ~= nil, tostring(projetL))
        -- Par le bouton d'action (clic droit : les 3) : chaque fonte réussie compte.
        b:Click("RightButton")
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        ecouler(4)
        assertEquals(3, p.faites[3304])
        assertTrue(b:GetText():find(" ×1$") ~= nil, "1 à faire : " .. b:GetText())
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        ecouler(4)
        assertEquals(4, p.faites[3304])
        assertEquals("fini", p.phase, "les 4 faites : Fini")
        sub = cible().sub:GetText()
        assertTrue(sub:find("ReadyCheck-Ready", 1, true) ~= nil and sub:find("4 faites", 1, true) ~= nil
            and not sub:find("×"), "finie : validée, son compte, " .. sub)
        assertTrue(cible().seg[1]:IsShown() and cible().seg[1]:GetWidth() > 140, "finie : la barre toute verte")
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "fonte", 3304)
        assertEquals(4, p.faites[3304], "rien de plus à compter")
    end)
    for n in pairs(faux) do T[n] = garde[n] end
    AzerothCommune.Conteneurs, C_Item.GetItemCount = G.Conteneurs, G.GetItemCount
    ComposantsDB.options.unlearned = G.unlearned
    Composants.Supprimer(p.id)
    ProfessionsFrame:Hide()
    if ComposantsFrame then ComposantsFrame:Hide() end
    if not ok then error(err, 0) end
end)

-- La Lettre du projet (#49) : 4 barres d'étain à fondre, 4 minerais en sac, et le personnage connecté n'a pas le Minage
-- (il a la Couture : sans aucun métier relevé, rien ne serait déduit). Le
-- libellé du bouton d'action suit la situation ; un clic, boîte ouverte, remplit la lettre du jeu sans l'envoyer. Les sacs
-- et les appels du courrier sont ceux du test ; l'envoi passe par le vrai crochet du socle (SendMail, MAIL_SEND_SUCCESS).
test("la Lettre du projet : le libellé du bouton d'action selon la situation, le clic remplit la lettre", function()
    local moi, BEL = UnitGUID("player"), "Player-" .. AzerothCommune.Royaume() .. "-00000BE1"
    local sacs, jointes, curseur, envois, poses = { [2771] = 4 }, {}, nil, 0, 0
    local function copie(t) if type(t) ~= "table" then return t end local c = {} for k, v in pairs(t) do c[k] = copie(v) end return c end
    local fiche, lots = copie(AzerothCommuneDB.chars[moi]), copie(AzerothCommuneDB.lots)
    local function champ() local t return { SetText = function(_, x) t = x end, GetText = function() return t end } end
    -- Les globales du test, rendues à la fin ; SendMail (crocheté par le socle) reste celui du simulateur.
    local faux = {
        GetProfessions = function() return 1 end, -- la Couture seule : le relevé du socle ne lui rend pas le Minage
        GetProfessionInfo = function() return "Couture", nil, 1, 75 end,
        InCombatLockdown = function() return false end,
        SendMailNameEditBox = champ(), SendMailSubjectEditBox = champ(),
        MailFrameTab_OnClick = function() end,
        ClickSendMailItemButton = function(i) if curseur then jointes[i], curseur, poses = curseur, nil, poses + 1 end end,
        GetSendMailItem = function(i) local j = jointes[i] if j then return "Minerai d'étain", 2771, 134, j end end,
        GetSendMailItemLink = function(i) if jointes[i] then return "|cffffffff|Hitem:2771::::::::|h[Minerai d'étain]|h|r" end end,
        CursorHasItem = function() return curseur ~= nil end,
        ClearCursor = function() curseur = nil end,
    }
    local G, GC = {}, { Conteneurs = AzerothCommune.Conteneurs, GetItemCount = C_Item.GetItemCount, C = {},
        unlearned = ComposantsDB.options.unlearned }
    ComposantsDB.options.unlearned = true -- la fonte entre dans l'arbre même quand personne ne la connaît
    for n, fn in pairs(faux) do G[n], _G[n] = _G[n], fn end
    local fauxC = {
        GetContainerNumSlots = function(sac) return sac == 0 and 1 or 0 end,
        GetContainerItemInfo = function() if sacs[2771] then return { itemID = 2771, stackCount = sacs[2771] } end end,
        PickupContainerItem = function() curseur = sacs[2771] end,
        SplitContainerItem = function(_, _, n) curseur = n end,
    }
    for n, fn in pairs(fauxC) do GC.C[n], C_Container[n] = C_Container[n], fn end
    AzerothCommune.Conteneurs = function(garder)
        return garder("Backpack") and { b = { items = { sacs[2771] and { id = 2771, count = sacs[2771] } } } } or {}
    end
    C_Item.GetItemCount = function(id) return sacs[id] or 0 end
    AzerothCommuneDB.chars[moi].professions, AzerothCommuneDB.chars[moi].recipes = { { name = "Couture", rank = 1, max = 75 } }, nil
    local p = Composants.NouveauProjet({ name = "Barres d'étain", lines = { { id = 3576, qty = 4 } } })
    local b
    local function maj() FireEvent("BAG_UPDATE_DELAYED"); ecouler(1) end
    -- Le joueur clique Envoyer : la lettre du jeu part avec ses pièces jointes, le jeu confirme, les sacs se vident d'autant.
    local function envoyer()
        local parti = 0
        for _, n in pairs(jointes) do parti = parti + n end
        SendMail(SendMailNameEditBox:GetText(), SendMailSubjectEditBox:GetText(), "")
        FireEvent("MAIL_SEND_SUCCESS")
        jointes, sacs[2771] = {}, sacs[2771] > parti and sacs[2771] - parti or nil
        envois = envois + 1
        ecouler(1)
    end
    local ok, err = pcall(function()
        Composants.Ouvrir(p.id)
        ecouler(1)
        for _, c in ipairs({ ComposantsFrame:GetChildren() }) do
            if c:GetObjectType() == "Button" and ((c:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) == "Fabriquer" then c:Click() break end
        end
        ecouler(1)
        b = ComposantsToutFabriquer
        -- Aucun de mes personnages n'a le Minage.
        assertEquals("Personne n'a le Minage", b:GetText())
        assertTrue(not b:IsEnabled(), "personne : grisé")
        -- Bélégar l'a. Boîte fermée : rien à cliquer.
        AzerothCommuneDB.chars[BEL] = { nom = "Bélégar Dupont", errors = {}, lots = {}, recipes = { Minage = { rank = 150, known = { [3304] = true } } } }
        maj()
        assertEquals("À envoyer à Bélégar (boîte aux lettres)", b:GetText())
        assertTrue(not b:IsEnabled(), "boîte fermée : grisé")
        assertNil(b:GetAttribute("type"), "pas de macro")
        b:Click("LeftButton")
        ecouler(1)
        assertNil(SendMailNameEditBox:GetText(), "boîte fermée : le clic ne fait rien")
        -- Boîte ouverte : le clic remplit « À : », le sujet et les pièces jointes ; rien n'est envoyé.
        MailFrame:Show(); FireEvent("MAIL_SHOW")
        ecouler(1)
        assertEquals("Préparer la lettre pour Bélégar", b:GetText())
        assertTrue(b:IsEnabled(), "boîte ouverte : cliquable")
        b:GetScript("OnEnter")(b)
        local bulle = {}
        for _, r in ipairs({ GameTooltip:GetRegions() }) do if r.GetText and r:GetText() then bulle[#bulle + 1] = r:GetText() end end
        GameTooltip:Hide()
        assertTrue(table.concat(bulle, "\n"):find("Lettre du projet pour Bélégar Dupont, qui a le Minage : 1 pièce jointe", 1, true) ~= nil, table.concat(bulle, " / "))
        b:Click("LeftButton")
        assertEquals("Lettre en préparation…", b:GetText())
        ecouler(2)
        assertEquals("Bélégar Dupont", SendMailNameEditBox:GetText(), "« À : » : le nom entier, la forme que le serveur accepte")
        assertEquals("Barres d'étain", SendMailSubjectEditBox:GetText())
        assertEquals(4, jointes[1], "les 4 minerais, la pile entière")
        assertNil(jointes[2], "une seule pièce jointe")
        assertEquals(0, envois, "Composants n'envoie pas")
        -- Posée : le bouton le dit, et un second clic ne reprend pas la pile déjà jointe.
        assertEquals("Lettre prête : clique Envoyer", b:GetText())
        assertTrue(not b:IsEnabled(), "lettre prête : grisé")
        b:Click("LeftButton")
        ecouler(2)
        assertEquals(1, poses, "pas de seconde pose")
        assertEquals("Lettre prête : clique Envoyer", b:GetText())
        -- L'avis ne s'affiche que sur son projet : un autre projet aux mêmes lignes propose sa lettre, le premier garde son avis.
        local q = Composants.NouveauProjet({ name = "Autres barres", lines = { { id = 3576, qty = 4 } }, phase = "fabriquer" })
        Composants.Ouvrir(q.id)
        ecouler(1)
        assertEquals("Préparer la lettre pour Bélégar", b:GetText())
        Composants.Supprimer(q.id)
        Composants.Ouvrir(p.id)
        ecouler(1)
        assertEquals("Lettre prête : clique Envoyer", b:GetText())
        -- Le joueur n'en laisse que 3 dans la lettre et l'envoie : il reste une pièce, la lettre suivante.
        jointes[1] = 3
        envoyer()
        assertEquals("Lettre suivante pour Bélégar", b:GetText())
        assertEquals(3, AzerothCommuneDB.chars[BEL].mail[1].items[1].count, "le socle l'a mise au courrier de Bélégar")
        -- Boîte fermée entre-temps : à envoyer ; rouverte, la suivante se prépare et part : tout est envoyé.
        MailFrame:Hide(); FireEvent("MAIL_CLOSED")
        ecouler(1)
        assertEquals("À envoyer à Bélégar (boîte aux lettres)", b:GetText())
        MailFrame:Show(); FireEvent("MAIL_SHOW")
        ecouler(1)
        -- La boîte se ferme pendant une pose : elle s'arrête, rien au curseur, et son avis ne revient pas.
        b:Click("LeftButton")
        MailFrame:Hide(); FireEvent("MAIL_CLOSED")
        ecouler(2)
        assertNil(curseur, "boîte fermée : rien au curseur")
        assertEquals("À envoyer à Bélégar (boîte aux lettres)", b:GetText())
        jointes = {} -- le jeu vide la lettre en fermant la boîte
        MailFrame:Show(); FireEvent("MAIL_SHOW")
        ecouler(1)
        assertEquals("Lettre suivante pour Bélégar", b:GetText(), "rouverte : pas d'avis resté de la pose arrêtée")
        b:Click("LeftButton")
        ecouler(2)
        assertEquals(1, jointes[1], "le minerai restant, pas les 3 déjà chez Bélégar")
        envoyer()
        assertEquals("Envoyé à Bélégar", b:GetText())
        assertTrue(not b:IsEnabled(), "envoyé : grisé")
        -- Les pièces envoyées sont chez « autres persos » (comptés d'office par les Besoins) : rien à racheter.
        local alts = ComposantsDB.options.alts
        ComposantsDB.options.alts = true
        local minerai = Composants.Arbre(p).caseDe.I2771
        ComposantsDB.options.alts = alts
        assertEquals(4, minerai.have[4], "les 4 minerais chez Bélégar")
        assertEquals(0, minerai.need, "rien à racheter")
    end)
    MailFrame:Hide(); FireEvent("MAIL_CLOSED")
    for n in pairs(faux) do _G[n] = G[n] end
    for n in pairs(fauxC) do C_Container[n] = GC.C[n] end
    AzerothCommune.Conteneurs, C_Item.GetItemCount = GC.Conteneurs, GC.GetItemCount
    AzerothCommuneDB.chars[moi], AzerothCommuneDB.lots, AzerothCommuneDB.chars[BEL] = fiche, lots, nil
    ComposantsDB.options.unlearned = GC.unlearned
    Composants.Supprimer(p.id)
    if ComposantsFrame then ComposantsFrame:Hide() end
    if not ok then error(err, 0) end
end)
