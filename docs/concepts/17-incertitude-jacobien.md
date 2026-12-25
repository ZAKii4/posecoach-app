# 17 — Incertitude d'un angle par le jacobien (D3, R6)

## Intuition
Un angle calculé sur trois points bruités est lui-même bruité. Le bruit compte d'autant plus
que les segments sont **courts** (un petit déplacement tourne beaucoup un segment court) et que
la **visibilité** est faible (le modèle est moins sûr). Afficher « 92° » sans marge trompe ;
« 92° ± 2° » dit la vérité.

## Formule (propagation au premier ordre)
Angle φ entre u = A − B et v = C − B. Ses dérivées exactes :

    ∂φ/∂A = (u_y, −u_x) / |u|²      ∂φ/∂C = (−v_y, v_x) / |v|²      ∂φ/∂B = −(∂φ/∂A + ∂φ/∂C)

Points indépendants, écart-type par axe σ = `pixel_noise_norm` × taille de l'image / max(v, `visibility_floor`) :

    Var(φ) = Σ_P [ (∂φ/∂P_x)² σ_P,x² + (∂φ/∂P_y)² σ_P,y² ]        σ_φ = √Var(φ)

C'est la règle générale Σ_φ = J Σ_points Jᵀ, avec J le jacobien (1 × 6).

## Exemple chiffré (exécuté, image 480 × 640)
Hanche (240, 250), genou (300, 380), cheville (250, 510) : angle 134,2°.
- visibilité 0,95 : σ = **1,70°** ;
- visibilité 0,6 : σ = **2,70°** ; un tirage Monte-Carlo de 20 000 bruits donne 2,70° (la
  formule est juste à mieux que 1 % ; un test l'exige à 5 %) ;
- segments 4 fois plus courts (personne loin), visibilité 0,95 : σ = **6,84°**.

## Limites
- Premier ordre : juste tant que σ est petit devant l'angle ; près de 0° ou 180°, la loi n'est
  plus gaussienne.
- Le bruit par point (`pixel_noise_norm` = 0,0035) vient de l'essai immobile du 19/12 ; les points
  sont supposés indépendants, alors que les erreurs de ML Kit sont en partie corrélées.
