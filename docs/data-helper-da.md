# Del dine spildata med Guide Data Helper

*Tjekket mod: All-in-One Guide Data Helper 1.1.2, Addon Manager v0.25.1 (mindst v0.25.0) og All-in-One Guide v0.3.1-beta.5.*

Guide Data Helper er en lille addon til WoW Forever, som hjælper med at gøre All-in-One Guide bedre. Den samler fakta om spillet, mens du spiller helt som normalt: hvor quest-givere står, hvor meget XP en quest giver, hvad mobs dropper, og den slags. Addon Manager sender dem til udvikleren, når du har lukket spillet. Du skal ikke gøre noget særligt, og der kommer ikke noget vindue i spillet.

Den er lavet til dig, der **ikke** bruger selve guiden, men gerne vil give en hånd med. Det er lige meget, om du spiller Alliance eller Horde, hvilken klasse eller race du har, og hvilket level du er. Alt hjælper.

**Kort om dine data:** Der bliver aldrig gemt navne: ikke dit karakternavn, din konto, din guild, din chat eller andre spillere. Data bruges kun af udvikleren til at forbedre guiderne og bliver aldrig offentlige. Mere i [Dine data](#dine-data).

Det tager tre trin:

1. [Hent Addon Manager](#trin-1-hent-addon-manager) (spring over, hvis du allerede har den)
2. [Installer Data Helper](#trin-2-installer-data-helper)
3. [Spil, og luk spillet bagefter](#trin-3-spil-og-luk-spillet-bagefter)

---

## Trin 1: Hent Addon Manager

Addon Manager er et lille program til Windows, som installerer og opdaterer guildens addons til WoW Forever. Det er også Addon Manager, der sender dine data, så den skal du have. Den er på engelsk, så knapperne står på engelsk her i guiden, præcis som du ser dem.

Har du den allerede? Så hop ned til [Har du en ældre Addon Manager?](#har-du-en-ældre-addon-manager).

### Hent filen

1. **Klik på dette link:** https://github.com/gettic/AddonManager/releases/latest/download/AddonManager.exe
   Linket giver dig altid den nyeste version, direkte fra den officielle GitHub-side.
2. **Gem filen `AddonManager.exe`.** Spørger din browser, om du vil beholde filen, så vælg at beholde den.

   ![Udgivelsessiden på GitHub med AddonManager.exe](images/data-helper-da/01-hent-addon-manager.png)

3. **Flyt filen til en almindelig mappe**, fx Skrivebord, Overførsler (Downloads) eller Dokumenter. Du behøver ikke installere noget, filen *er* programmet.
   - Læg den **ikke** inde i din WoW-mappe. Så kan den ikke opdatere sig selv.

*Spiller du på Linux eller Steam Deck?* Der findes en Linux-udgave (stadig beta): https://github.com/gettic/AddonManager/releases/latest/download/AddonManager-x86_64.AppImage. Den skal gøres kørbar én gang (højreklik, **Properties**, **Permissions**, **Is executable**). Resten af guiden er den samme, men knappen hedder **Settings** uden tandhjul, og boksen nederst hedder **Betas**.

### Første start

4. **Dobbeltklik på `AddonManager.exe`.**
5. **Viser Windows en blå boks, der hedder "Windows protected your PC"** (på dansk "Windows beskyttede din pc"), så klik på **More info** ("Flere oplysninger"). Det er normalt, fordi programmet ikke er signeret.
6. **Klik på knappen Run anyway** ("Kør alligevel"), som nu er kommet frem. Boksen kommer kun de første gange.

   ![Windows-boksen med More info og Run anyway](images/data-helper-da/02-windows-beskyttede.png)

7. **Addon Manager åbner** efter et sekunds tid. Vinduet hedder *Guild Addon Manager*, er mørkt med guldkanter, og øverst står "Gettic's Addon Manager - A Member of Dane Hird".
8. **Den leder selv efter WoW Forever.** Kig på feltet øverst:
   - **Står der en sti** (fx `...\World of Warcraft\_forever_`), har den fundet spillet. Gå videre til trin 10.
   - **Står der i stedet** `(not chosen)` i feltet, og nederst i vinduet `I couldn't find WoW Forever on this PC. Click Choose folder and pick the folder where WoW Forever is installed.`, så gå til trin 9.
9. **Klik på knappen Choose folder...** ud for feltet og vælg den mappe, hvor WoW Forever er installeret (typisk mappen `_forever_` inde i `World of Warcraft`). Klik på **Vælg mappe**.
   - Siger den `That folder doesn't look like WoW Forever.`, så har du valgt en forkert mappe. Vælg den mappe, der har mapperne `Interface` og `WTF` inde i sig.

   ![Addon Manager første gang: WoW fundet og ikke fundet](images/data-helper-da/03-am-foerste-start.png)

10. **Vent et øjeblik**, mens den tjekker for nye versioner. Knapperne er grå imens. Bagefter står der en linje nederst, fx `1 addon isn't installed yet.` Nu er Addon Manager klar.

Addon Manager husker din mappe, så næste gang skal du bare åbne den.

### Har du en ældre Addon Manager?

Data Helper vises kun i **Addon Manager v0.25.0 eller nyere**. Din version står nederst til højre i vinduet.

1. **Åbn Addon Manager.** Er der en nyere version, kommer der en bar øverst: `Addon Manager v0.25.1 is out.`
2. **Klik på den røde knap Update now.** Den henter den nye version, skifter sig selv ud og starter igen af sig selv.

   ![Opdateringsbaren med Update now](images/data-helper-da/04-am-opdatering.png)

Står der i stedet `This copy can't update itself where it is.`, ligger filen et sted, hvor den ikke må skrive (fx inde i WoW-mappen). Klik på **Open download page**, hent den nye fil, og læg den i en almindelig mappe som beskrevet ovenfor.

---

## Trin 2: Installer Data Helper

1. **Luk WoW**, hvis spillet kører. (Det går også med spillet åbent, men så skal spillet genstartes bagefter.)
2. **Åbn Addon Manager** og vent, til knapperne ikke længere er grå.
3. **Find rækken "Guide Data Helper"** i listen. Den står lige under All-in-One Guide (og guidens route packs). I kolonnen *Status* står der "Not installed".

   ![Addon Manager-listen med Guide Data Helper og Install-knappen](images/data-helper-da/05-am-liste-install.png)

4. **Klik på den røde knap Install** ude til højre i den række.
   - Bemærk: knappen **Install all** nederst installerer *ikke* Data Helper. Brug rækkens egen **Install**-knap. Når den først er installeret, holder **Update all** den opdateret.
5. **Læs linjen nederst i vinduet.** Der står:
   `Guide Data Helper v1.1.2 installed. Type /reload in WoW (or restart it) to use it.`
   Rækken skifter til "Up to date" (grøn).

### Tjek at den er slået til i spillet

Nye addons er som regel slået til af sig selv.

6. **Start WoW Forever** og vent, til du står ved character select (der hvor du vælger karakter).
7. **Klik på knappen AddOns** nederst til venstre.
8. **Sørg for, at der er flueben** ud for "All-in-One Guide Data Helper".

   ![AddOns-listen med flueben ud for All-in-One Guide Data Helper](images/data-helper-da/06-addons-flueben.png)

9. **Klik på Okay** og log ind på din karakter som normalt.

### Tjek at den optager

Data Helper siger ikke noget, når du logger ind. Du kan altid spørge den:

10. **Skriv `/aogdata`** i chatten og tryk Enter.
11. **Du får én linje i chatten**, der starter med det grønne navn *All-in-One Guide Data Helper:*:

    `All-in-One Guide Data Helper: recording. 0 facts recorded, 0 pages ready for the Addon Manager. Type /aogdata off to stop.`

    ![Chatten med statuslinjen fra /aogdata](images/data-helper-da/07-chat-status.png)

    - **recording** betyder, at den optager. Så er alt i orden.
    - **facts recorded** er hvor mange fakta, den har gemt indtil nu. Tallet vokser, mens du spiller.
    - **pages ready for the Addon Manager** er hvor mange "sider" med fakta, der er klar til at blive sendt. Det tager lidt tid, før den første side er klar.
    - Står der `starting.`, så er du lige logget ind. Skriv `/aogdata` igen om et øjeblik.

Linjen er på engelsk, ligesom resten af addon'en. Slutter linjen med `(check: ...)`, har addon'en fundet en fejl i sig selv. Du behøver ikke gøre noget, men du må gerne skrive det i Discord-kanalen #gettics-guide-support-desk.

---

## Trin 3: Spil, og luk spillet bagefter

Nu skal du bare spille, som du plejer. Sådan kommer dine data frem:

1. **Spil som normalt.** Data Helper gemmer fakta i spillets egen gemmefil på din PC.
2. **Luk WoW, når du er færdig.** Spillet skriver gemmefilen, når du logger ud eller lukker spillet.
3. **Åbn Addon Manager** (eller lad den være åben). Når WoW er lukket, sender den de nye sider af sig selv, uden at spørge. Den gør det, når den starter, og ellers cirka hvert 10. minut, så længe den er åben.

Det er det hele. Data Helper sender aldrig noget selv (addons i WoW kan ikke sende noget ud af spillet), og Addon Manager rører ikke filen, mens spillet kører. Hver side bliver kun sendt én gang.

Deling er slået til fra start. Hvis du en dag vil slå den fra, gør du det under **⚙ Settings** i Addon Manager.

---

## Hvis du også har All-in-One Guide

Så behøver du ikke Data Helper. Guiden optager selv de samme fakta, og Addon Manager sender dem på samme måde.

Har du begge installeret, er det **guiden, der optager**, og Data Helper holder pause, så intet bliver optaget to gange. `/aogdata` siger så:

`All-in-One Guide records the game facts for you, so this helper stays idle. Type /aogdata off to stop all recording.`

![Statuslinjen med kun Data Helper og med All-in-One Guide også](images/data-helper-da/08-status-med-og-uden-guide.png)

Du kan sagtens afinstallere Data Helper, når du har guiden. Du mister intet.

---

## Dine data

- **Hvad gemmes:** fakta om spillet, fx quests (XP, quest-givere, mål), hvor mobs og NPC'er står (afrundet til hele procent af kortet), drops og loot, sælgere og trænere, flyveruter, hvilke grove felter af kortet du kommer igennem (uden tidspunkter), og om din karakter: race, realm, klasse, spec, level, talentvalg og gear item level.
- **Hvad gemmes aldrig:** dit karakternavn, din konto, BattleTag, guild, chat, andre spillere, hvor meget guld du har eller dit helbred.
- **Hvem ser det:** kun udvikleren, til at forbedre guiderne. Data bliver aldrig offentlige. Addon Manager sender en tilfældig kode med, som ikke er knyttet til din konto, og serveren gemmer ikke din IP-adresse.
- **Hvornår sendes det:** kun af Addon Manager, og kun når WoW er lukket.

Vil du holde en pause med optagelsen, skriver du `/aogdata off` i spillet (og `/aogdata on` for at starte igen).

---

## Spørgsmål og svar

**Skal jeg have All-in-One Guide for at bruge Data Helper?**
Nej. Data Helper er netop til dig, der ikke bruger guiden.

**Jeg kan ikke finde "Guide Data Helper" i Addon Manager.**
- Tjek, at du har Addon Manager v0.25.0 eller nyere (versionen står nederst til højre). Klik på **Update now**, hvis baren er der.
- Klik på **Check again** (eller tryk F5).
- Rækken hedder "Guide Data Helper" i Addon Manager og "All-in-One Guide Data Helper" i spillet. Det er den samme addon.

**Jeg klikkede på Install all, men Data Helper kom ikke med.**
Det er med vilje. Data Helper bliver kun installeret med sin egen **Install**-knap, så ingen får den uden at vælge det.

**Står den ikke i AddOns-listen i spillet?**
Luk spillet helt og start det igen.

**`/aogdata` gør ingenting.**
Så er addon'en ikke slået til. Se [Tjek at den er slået til i spillet](#tjek-at-den-er-slået-til-i-spillet).

**Tallet "pages ready" står på 0.**
Helt normalt. Fakta bliver samlet til sider lidt efter lidt. Bliv ved med at spille.

**Kan jeg installere den uden Addon Manager?**
Ja, fra udgivelsen `helper-v1.1.2` på https://github.com/gettic/All-in-One-Guide/releases (filen `AllinOneGuideHelper-v1.1.2.zip`, der pakkes ud, så mappen `AllinOneGuideHelper` ligger direkte i `Interface\AddOns`). Men uden Addon Manager bliver dine data aldrig sendt, så de hjælper ikke guiden.

**Betyder det noget, om jeg spiller Alliance eller Horde, eller hvilket level jeg er?**
Nej. Alle fraktioner, klasser, racer og levels hjælper, også hvis du spiller flere karakterer.

**Der står "these facts were saved by a newer version of this helper".**
Så kører du en ældre Data Helper end den, der gemte data. Opdater den i Addon Manager.

**Hvor kan jeg få hjælp?**
I Discord-kanalen #gettics-guide-support-desk. Der svarer en AI-hjælper, og fejl bliver sendt videre til udvikleren.

