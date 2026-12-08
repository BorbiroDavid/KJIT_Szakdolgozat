# KJIT_Szakdolgozat
HUN-REN SZTAKI-val együttműködve a KJIT-n írt szakdolgozatom:
**Adatvezérelt és physics-informed neurális hálózatok fejlesztése MATLAB/Simulink környezetben gépjármű-dinamika modellezésére**

**Szerző:** Borbiró Dávid  
**Intézmény:** Budapesti Műszaki és Gazdaságtudományi Egyetem (BME) – Közlekedés- és Járműirányítási Tanszék (KJIT)

---

## Áttekintés

A repository a gépjármű-dinamikai kerék-oldalerő becsléshez kifejlesztett MATLAB/Simulink tanítási és kiértékelési keretrendszert tartalmazza. A rendszer azonos feltételek mellett hasonlítja össze:
- a tisztán adatvezérelt mély neurális hálózatot (`DNN`),
- az ismert nemlineáris Magic Formula 6.1 abroncsmodellel támogatott fizikailag informált hálózatot (`PINN_KNOWN`),
- valamint az egyszerűsített lineáris abroncsközelítéssel regularizált fizikailag informált hálózatot (`PINN_UNKNOWN`)

interpolációs és extrapolációs járműdinamikai vizsgálatokban, IPG CarMaker referenciaadatokon.

## Fájlstruktúra

| Fájlnév | Leírás |
| :--- | :--- |
| `RUN_ME.m` | Fő vezérlő szkript (adatelőkészítés, többszörös tanítási ciklus, Simulink szimuláció és kiértékelés). |
| `unpack_dataset.m` | Az IPG CarMaker `.mat` adathalmazok egységes beolvasása és előszűrése. |
| `Create_XY_interp.m` | Interpolációs tanító- és teszthalmaz előállítása kivágott $\|\dot{\psi}\|$ sávval. |
| `Create_XY_extrap.m` | Extrapolációs tanító- és teszthalmaz előállítása felső $\|\dot{\psi}\|$ korláttal. |
| `Create_Net.m` | Tisztán adatvezérelt `dlnetwork` tanítása (`trained_din_v3.mat`). |
| `Create_PINN.m` | Fizikailag informált hálózatok (`KNOWN` és `UNKNOWN`) tanítása hibrid veszteségfüggvénnyel. |
| `physics_params.m` | Referenciajármű-paraméterek és `MFeval` alapú oldalkúszási merevség meghatározása. |
| `physics_model.m` | Terhelésátrendeződés, kerék-kúszásszögek és elméleti oldalerők számítása. |
| `physics_loss.m` | Dimenziótlan oldalirányú erő- és legyezési nyomatékegyensúlyi reziduumok. |
| `tire_loss.m` | Huber-alapú abroncsmodell-regularizációs veszteségkomponens. |
| `car_net_sim.slx` | Simulink validációs modell a három hálózat párhuzamos kiértékeléséhez. |
| `evaluate_results.m` | Futtatásonkénti és átlagolt `.txt` táblázatok, valamint 300 DPI-s `.png` grafikonok exportálása a `results/` mappába. |
| `CM_data_neu_v3.mat`, `CM_data_own-v2.mat` | Normál (`standard`) és határhelyzeti (`unstable`) IPG CarMaker szimulációs adatsorok. |
| `RT_245_35R21_fitted.mat` | Illesztett Magic Formula 6.1 gumiabroncs-paraméterstruktúra. |

## Követelmények és futtatás

**Szükséges szoftverek és kiegészítők:**
- MATLAB & Simulink
- Deep Learning Toolbox
- [MFeval](https://www.mathworks.com/matlabcentral/fileexchange/63618-mfeval) (MATLAB Add-On / Path)
- *(Opcionális)* Parallel Computing Toolbox CUDA-kompatibilis GPU-gyorsításhoz

**Használat:**
1. Állítsd a MATLAB aktuális munkakönyvtárát erre a mappára.
2. A `RUN_ME.m` elején válaszd ki a vizsgálati módot (`Create_XY_interp.m` vagy `Create_XY_extrap.m`), illetve a kívánt adathalmaz-párosítást (`"standard"` / `"unstable"`).
3. Futtasd a `RUN_ME.m` szkriptet — az eredmények automatikusan a `results/<eset_azonosito>/` mappába mentődnek.
