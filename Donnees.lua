-- Composants, la base : les données relevées se lisent par les questions du socle Azeroth Commune (requis, ADR 0005 de
-- l'atelier) : Inventaire, Personnages, Metiers, QuiSaitFabriquer, BaseDesRecettes, Cours, EtatHV, PrixAchat, Depot, Objet,
-- TrouverObjet. Poser une question y souscrit. Aucune donnée relevée n'est sauvegardée ici (ADR 0002 de l'atelier).
-- ComposantsDB ne garde que les données propres de Composants : projets, réglages (options de calcul, angle du bouton).
local _, ns = ...

local lib = AzerothCommune

-- La base des recettes du socle (les recettes vues, puis sa réserve extraite du client) ; lecture seule. Chaque recette porte la
-- compétence pour l'apprendre (level) quand la réserve la connaît (AzerothCommune#64).
function ns.recipes() return lib.BaseDesRecettes() or {} end

-- Les recettes que connaît l'un de mes personnages (guid ; nil : le connecté), tous métiers : { [clé] = true }.
function ns.connuesDe(guid)
  local t = {}
  for _, m in pairs(lib.Metiers(guid) or {}) do
    for k in pairs(m.connues or {}) do t[k] = true end
  end
  return t
end

-- L'état des prix de l'HV, pour la barre d'état : d'où ils viennent, ou comment les avoir.
function ns.texteHV()
  local e = lib.EtatHV()
  if e.scan then return "HV du " .. e.scan end
  if e.fournisseur then return "prix de l'HV : " .. e.fournisseur end
  return "HV jamais scanné : ouvre l'hôtel des ventes"
end

-- Un perso du joueur est rangé sous son GUID ; son nom « Prénom Nom » (« ? » si le socle ne le connaît pas) ; son prénom,
-- pour un affichage court.
function ns.nomPerso(guid)
  local p = lib.Personnage(guid)
  return p and p.nom or "?"
end
function ns.prenom(guid) return (ns.nomPerso(guid):match("^%S+")) end

-- Montants, noms d'objets, fenêtres : ceux du socle.
ns.money, ns.moneyShort, ns.moneySigned, ns.newWindow = lib.Argent, lib.ArgentCourt, lib.ArgentSigne, lib.Fenetre
function ns.itemLabel(id) return lib.NomObjet(id) end
function ns.findItem(text) return lib.TrouverObjet(text) end
-- Le nom d'un objet (relevé, catalogue du client, cache du jeu), ou nil.
function ns.nomObjet(id)
  local o = lib.Objet(id)
  return o and o.nom
end

-- ComposantsDB : { projets, projetSeq, courant, brouillon et transformations (les projets de passage, Projet.lua),
--   recolte (Besoins.lua), options (de calcul), minimap_angle (le socle) }. La liste ordonnée des projets mis dans les Besoins (besoins) est partie avec les phases :
--   purgée (chaque projet a ses Besoins).
local OPTIONS = { bags = true, bank = true, alts = false, unlearned = false }
function ns.db()
  ComposantsDB = ComposantsDB or {}
  ComposantsDB.projets = ComposantsDB.projets or {}
  ComposantsDB.besoins = nil
  if not ComposantsDB.options then
    ComposantsDB.options = {}
    for k, v in pairs(OPTIONS) do ComposantsDB.options[k] = v end
  end
  return ComposantsDB
end
