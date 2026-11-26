# Huojuva torni

Suomalaisesta huojuvasta tornista inspiroitunut 3D-fysiikkapeli, tehty **Godot 4.7** -pelimoottorilla.
Vedä palikoita tornista kaatamatta sitä – mitä pidemmälle peli etenee, sitä monimutkaisempia torneja tulee vastaan.

> **Tila:** prototyyppi v0.1 – ensimmäinen taso ("Klassikko") on valmis. Uudet tornimuodot ovat työn alla.

| Päävalikko | Peli käynnissä | Taso läpäisty |
| --- | --- | --- |
| ![Päävalikko](docs/screenshots/menu.jpg) | ![Pelinäkymä](docs/screenshots/gameplay.jpg) | ![Taso läpäisty](docs/screenshots/win.jpg) |

## Pelin idea

- Torni on 18 kerrosta korkea, ja jokaisessa kerroksessa on kolme palikkaa ristikkäin.
- **Tavoite:** poista tornista 10 palikkaa. Kun tavoite on täynnä ja torni pysyy pystyssä vielä 3 sekuntia, taso on läpäisty.
- Osa palikoista on hieman ohuempia. Ne ovat **löysiä** ja liukuvat helposti ulos. Täysikokoiset palikat kantavat yläpuolista
  kerrosta: jos vedät **tiukkaa** palikkaa, koko torni liikkuu mukana.
- Ylimmän kerroksen palikoihin ei saa koskea.
- Huojuntamittari kertoo, kuinka levoton torni on. Jos torni kaatuu, taso pitää aloittaa alusta.

## Ohjaus

| Toiminto | Näppäin |
| --- | --- |
| Tartu palikkaan ja vedä tai työnnä sitä | Vasen hiiri palikan päällä + veto |
| Kierrä kameraa tornin ympäri | Oikea hiiri + veto, vasen hiiri tyhjän kohdan päällä + veto, A / D tai ← / → |
| Zoomaa | Hiiren rulla, Q / E |
| Kameran korkeus | W / S tai ↑ / ↓, keskihiiri + veto |
| Tauko | Esc tai P |
| Näytä / piilota ohjeet | H |
| Koko näyttö | F11 |

## Käynnistäminen

1. Asenna [Godot 4.7](https://godotengine.org/download) (testattu versiolla 4.7.2, tavallinen versio – ei .NET-versiota).
2. Avaa Godotin projektinhallinta ja tuo tämän kansion `project.godot`.
3. Paina **F5**. Peli käynnistyy päävalikkoon.

Projekti käyttää Godotin GL Compatibility -renderöijää (laajin laitetuki) ja Jolt-fysiikkaa.
Ulkoisia resursseja ei tarvita: puupinnat tehdään shaderilla ja äänet syntetisoidaan koodissa.

## Projektin rakenne

```
scenes/
  main_menu.tscn   Päävalikko, taustalla pyörivä koristetorni
  game.tscn        Pelitaso: näyttämö, torni, kamera, hiiren käsittely ja HUD
  hud.tscn         Pelin käyttöliittymä sekä tauko-, voitto- ja häviöikkunat
  stage.tscn       Yhteinen näyttämö: valot, ympäristö ja pöytä
  block.tscn       Yksittäinen puupalikka (RigidBody3D)
scripts/
  game.gd          Autoload "Game": kohtausvaihdot, tallennus, näppäimet ja äänet
  levels.gd        Tasojen määrittelyt
  tower.gd         Tornin rakentaminen, rakennusanimaatio, kaatumisen ja huojunnan valvonta
  block.gd         Palikan ulkoasu ja "käsi", joka vetää palikkaa rajoitetulla voimalla
  grabber.gd       Palikan osoittaminen ja vetäminen hiirellä
  orbit_camera.gd  Tornia kiertävä kamera
  game_level.gd    Pelitason tilakone (intro → asettuminen → peli → tarkistus → voitto/häviö)
  hud.gd           HUDin logiikka
  main_menu.gd     Päävalikon logiikka
  sfx.gd           Proseduraaliset ääniefektit
shaders/wood.gdshader  Proseduraalinen puupinta (vuosirenkaat, syyt, reunojen tummennus, lankut)
ui/theme.tres          Yhteinen käyttöliittymäteema
```

## Uuden tason lisääminen

Tasot ovat taulukossa `scripts/levels.gd`. Uusi taso lisätään uutena sanakirjana:

```gdscript
{
	"name": "Korkea torni",
	"description": "24 kerrosta – torni huojuu jo pelkästä katseesta.",
	"layers": 24,
	"blocks_per_layer": 3,
	"block_size": Vector3(1.5, 0.3, 0.5),  # pituus, korkeus, leveys
	"goal": 12,
	"locked_top_layers": 1,
	"seed": 0,  # 0 = satunnainen torni joka kerta
},
```

Kun tasoja on useampi, voittoikkunan **Seuraava taso** -painike aktivoituu automaattisesti.

## Fysiikan säätö

Hyvä tuntuma vaati muutaman säädön, jotka kannattaa säilyttää:

- Fysiikka päivittyy **120 Hz**:n taajuudella, ja Joltin solver-askeleet ovat 16 / 4 (`project.godot`).
- Joltin `penetration_slop` on **0.002**. Oletusarvo 0.02 "nielee" löysien palikoiden 13 mm:n korkeuseron, jolloin nekin jäävät jumiin.
- Kerrokseen ei arvota kahta ohutta reunapalikkaa. Silloin yläpuolinen kerros keinuisi keskipalikan varassa ja koko torni kallistuisi heti alussa.
- Löysiä palikoita arvotaan aina vähintään tavoite + 2, joten satunnainen torni ei ole koskaan mahdoton.
- Palikkaa vetää "käsi", jonka voima on rajattu 12-kertaiseksi palikan painoon nähden (`block.gd`). Siksi tiukka palikka ei
  liiku, vaan torni alkaa huojua.

## Tiekartta

- [ ] Taso 2 ja uudet tornimuodot (esim. 4 palikkaa kerroksessa, kapeneva ja kierretty torni)
- [ ] Asetukset: äänenvoimakkuus ja hiiren herkkyys
- [ ] Klassinen sääntö: poistettu palikka nostetaan tornin huipulle
- [ ] Vientipaketit (Windows, Web)
