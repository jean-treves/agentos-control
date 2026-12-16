# Sections

## Aperçu
L'état en un coup d'œil : host, arrêt d'urgence, disjoncteur, approbations en attente, offres du jour.
Dessous : les agents actifs et les contrôles de santé, dont la RAM des résidents.

## Apprendre
Une page web servie par le host : des questions pour apprendre, et des dépôts proposés à noter. Tes réponses et
tes avis sont envoyés au host sans **Touch ID**. Si le host ne sert pas l'interface web, la section affiche un
simple message.

## Conversation
Ton chat avec Sonnet 5.5 sur un projet, par ton abonnement Claude. À l'ouverture, tu choisis le projet et le mode :
Lecture + délégation (Sonnet lit le projet, le vault et la mémoire, n'écrit rien) ou Lecture, modification +
délégation (Sonnet écrit dans un worktree créé pour la conversation, chaque demande d'autorisation vient dans
Approbations, et Promouvoir, avec **Touch ID**, fait entrer le diff dans le projet). Quand vous êtes d'accord,
Sonnet propose des cartes : tu les ajustes, puis Déléguer ouvre une relecture qui montre chaque carte en entier
(titre, projet, vérification, mode de sortie, mode agentique, modèle, effort). Confirmer (**Touch ID**) crée, valide
et lance tous les briefs d'un coup ; seuls Diagnostic et Essai + PR se délèguent. Chaque message consomme ton quota
Claude : au-delà de 85 % la section prévient ; quota épuisé, rien n'est envoyé, la conversation reste lisible et ses
cartes restent délégables.

## Système
L'état du Mac en direct : « Santé du Mac » (le verdict et ses raisons), trois tuiles CPU, GPU et Mémoire avec la valeur du moment et l'historique (échelle fixe de 0 à 100 %), puis charge, cœurs, swap, disque libre, température et batterie (un fait absent n'est pas affiché). « Plus gourmandes » classe jusqu'à 8 apps par CPU, GPU et RAM. Seuils : sous 60 % normal, de 60 à 85 % élevé, au-dessus de 85 % critique (la mémoire suit la pression, pas la part utilisée) ; l'icône et le mot disent le niveau, la couleur ne le dit pas seule. Relu toutes les 5 s. Les chiffres viennent du widget de bureau : masqué ou en veille, la section affiche « Données indisponibles » plutôt que des valeurs périmées.

## Commandes
Les boutons d'AgentOS, rangés par famille (Mac, Courrier et veille, Apprendre, Agents et relais). Chaque
lancement demande **Touch ID** ; le suivi est dans Runs. Les briefs en attente ont leur propre section, Briefs.
Le nettoyage du Mac (proposer, puis mettre à la corbeille) se lance depuis le résultat « Mac : diagnostic »,
dans Résultats ; le ménage des runs depuis Runs ▸ Ménage.

## Briefs
Les briefs en attente, écrits par /passover dans Claude Code (ceux de la Conversation partent déjà validés) : tu
les relis, tu les modifies ici ou dans Obsidian, tu les valides (**Touch ID**), puis tu lances un brief validé.
Supprimer envoie le brouillon dans la corbeille du vault (**Touch ID**).

## Résultats
Ce que les commandes ont produit. À gauche, les commandes qui ont des résultats (date relative du dernier, et son statut en mot, pas seulement en couleur) ; à droite, les résultats de la commande choisie, le plus récent en haut, chacun avec sa date, son statut et son texte en entier, sélectionnable. « Copier » met le texte dans le presse-papiers. Un résultat de type « run » est la sortie d'un run, un « reçu » est la trace laissée par une commande qui n'ouvre pas de run. Relu toutes les 10 s ; les 60 plus récents sont lus.

## Approbations
Ce qu'un agent n'a pas le droit de faire seul. Tu approuves ou tu refuses, avec Touch ID.
Sans réponse avant le délai : refus. Chaque nouvelle demande envoie une notification.

## Runs
Chaque exécution d'un agent : source, statut, durée, journal. Un run appartient à une tâche.

## PostgreSQL
Le PostgreSQL 18 local avec TimescaleDB (Homebrew, base `quant`, localhost:5432) : une seule base pour les cours ajustés des 13 tickers de la watchlist, que tous les projets quant lisent en SQL au lieu de retélécharger leurs CSV. La table `prices` est une hypertable (découpée par tranches de temps) et `prices_weekly` un agrégat continu. La section montre l'état du serveur, la couverture par ticker, le repo `quant/timescale-lab` qui la remplit (`load_prices.py`, idempotent) et un tuto pas à pas. Serveur éteint : la section dit comment le relancer (`brew services start postgresql@18`).

## Traces
Phoenix (127.0.0.1:6006) dans la page : une trace par run fini, rebâtie depuis le journal (outils, arbitre, approbations et leur attente, vérification, note Haiku). Une vue, jamais une source : la commande « Phoenix : exporter les traces » envoie les runs pas encore exportés. Phoenix éteint : la section dit comment le relancer.

## Terminal
Une session Hermès interactive dans un vrai terminal (onglet Hermès), lancée dans ton dossier personnel avec ~/.local/bin/hermes, à côté de ce que les runs changent (onglets En cours et Fil en direct). La session reste ouverte quand tu changes d'onglet ou de section ; « Nouvelle session » l'arrête, après confirmation, et en ouvre une neuve. Quand Hermès s'arrête, une barre en bas donne son code de sortie et « Relancer Hermès ». Rien ne passe par le réseau : le terminal tourne dans l'app.

## Direct
Le journal d'AgentOS en direct, comme agentos tail dans tmux : deux colonnes, Claude et Hermès, une ligne par événement (heure, run, type, résumé), relues toutes les 3 s tant que la section est ouverte, en rouge pour les refus, les erreurs, le budget et le disjoncteur, en vert pour le début et la fin d'un run, et un clic sur une ligne copie l'identifiant du run.

## Modèles
Les modèles sur lesquels Hermès peut exécuter un brief (onglet de Runs) : prix par million de jetons en entrée, en cache et en sortie, contexte, limites (requêtes par minute et par jour, budget), puis sur 7 jours les appels, le taux de succès, la latence médiane et un coût plafond calculé aux prix catalogue. L'ordre par défaut suit le verdict : défaut, validé, à l'essai, écarté ; un clic sur un en-tête trie par cette colonne, un clic sur une ligne montre son benchmark et sa note. Relu toutes les 60 s depuis /api/models/executors ; « — » veut dire que le catalogue ne donne pas la valeur.

## Pull requests
Les runs Hermès en mode pr qui attendent ta décision (des PR locales : rien n'est poussé sur GitHub), du plus récent au plus ancien, comme le choix de « Relecture : promouvoir ». À gauche le titre, le modèle, la date, la pastille de vérification et les marques ⚠ ; à droite les chiffres du run (appels d'outils, durée active, refus du bac à sable), la fin de la vérification, les fichiers touchés et le diff exact que la promotion fusionnerait, en lecture seule. « Promouvoir (commit) » fusionne avec un commit, « Promouvoir sans commit » pose le diff dans ton arbre, « Écarter » met le run de côté : les trois passent par Touch ID et par les commandes promote et dismiss. Une vérification rouge grise Promouvoir, pas Écarter. Le badge de la barre latérale compte les PR en attente (relu toutes les 30 s).

## Diffs
Ce que les agents changent en ce moment dans un dépôt (un projet du registre ou un worktree), comme git diff HEAD : les fichiers les plus récemment modifiés d'abord, les fichiers non suivis en fichiers neufs, vert pour les ajouts et rouge pour les suppressions, relu toutes les 3 s tant que la section est ouverte et redessiné seulement quand le diff change ; les fichiers qui ressemblent à des secrets (.env, clés, config.yaml) sont listés sans leur contenu, et « tronqué » dit que des fichiers ou des lignes ont été coupés.

## Commits
Les commits qui arrivent sur la branche d'un dépôt, le plus récent d'abord (auteur, heure, fichiers et lignes changés), relus toutes les 3 s depuis le dernier vu : un nouveau commit est surligné un instant, et un clic sur un commit déplie son patch, masqué comme celui des Diffs.

## Modifs
Les modifications de code que les agents font au fil de l'eau, en une seule colonne, la plus récente en bas : un titre par projet, puis pour chaque édition le fichier, l'outil, l'heure et la session, et ses lignes de diff (vert pour les ajouts, rouge pour les suppressions), relues toutes les 3 s depuis la dernière vue ; « (contenu masqué) » signale un fichier qui ressemble à un secret et « … tronqué » un diff coupé par le host.

## Tâches
Le travail confié aux agents. « En cours » par défaut ; « Toutes » montre aussi l'historique (terminées, tuées, annulées, échouées).

## Agents
Qui fait quoi pour qui, en trois colonnes : les mandats (brief, tâche), les runs d'agents (Claude, Hermès, les jobs d'AgentOS) et leurs derniers outils et approbations, relus toutes les 5 s depuis le journal (24 runs au plus, 4 actions par run). Une flèche « relecture » relie la revue Claude au run Hermès qu'elle relit. Un clic sur un agent ouvre son transcript, déjà masqué, en lecture seule : cette vue ne lance, n'arrête et n'approuve rien.

## Mémoire
Une recherche, deux sources : le vault et les documents, et les sessions ai-memory.
Clic sur une note : Obsidian. Clic sur une session : sa page. Filtre par source, tri par pertinence ou par date.

## Journal
Les newsletters en journal : édition de midi (recap du matin) et édition du soir, avec l'archive par date ; « Graphes » réunit les graphiques du jour.
Lecture seule : la commande « Newsletters : recap matin et soir » le remplit.

## Veille
« Pour toi » (les dix dépôts du jour), « Général » (tendances GitHub gardées par le recap) et les concepts qui montent dans les newsletters et les dépôts.
Lecture seule.

## Stockage
Disque libre et dernier scan d'optimisation.
« Copier » met la commande de nettoyage dans le presse-papiers : rien ne s'exécute, tu la lances toi-même.
« Lancer le scan » demande Touch ID.

## Veille emploi
Les offres du jour (job-radar), triées par étoiles, et le suivi des candidatures.
Clic sur une offre : navigateur. « Lancer job-radar » demande Touch ID.

## Réglages
Ouvrir à la connexion ; afficher la fenêtre au lancement.
Fenêtre au lancement désactivée : l'app démarre dans la barre des menus seule.

# Concepts

## Host
Le serveur local d'AgentOS (127.0.0.1:3107). L'app n'agit jamais seule : elle lit et commande par lui.

## Arrêt d'urgence
Actif : aucun nouveau run ne démarre. Le déclencher ou le lever demande Touch ID.

## Disjoncteur
S'ouvre seul après 3 échecs de suite : plus aucun lancement. « Fermé » est l'état normal.
Il se referme seul après un délai, ou tout de suite avec « Réarmer » (Touch ID).

## Touch ID
Tout ce qui lance, arrête ou autorise passe par Touch ID. Lire ne le demande jamais.

## Résidents
Les 5 processus toujours en marche : host, Hermès, freellmapi, ai-memory et l'app.
Plafond : 500 Mo à eux cinq (contrôle « residents » de l'Aperçu).

## Barre des menus et Dock
Fenêtre ouverte : icône dans le Dock. Fenêtre fermée : l'app reste dans la barre des menus
(approbations, arrêt d'urgence, « Ouvrir AgentOS »).

## Brief
Le contrat d'un run, rangé dans le vault (05-Agent-OS/passover). À la validation, AgentOS scelle son empreinte
(sha256) au journal : le run utilise exactement ce texte. Toute modification après validation en refait un brouillon.

## Mode agentique
Qui répond aux demandes de l'exécutant. Accepter les diffs : l'arbitre peut refuser, l'approbation reste à toi.
Auto : l'arbitre tranche seul les demandes « confirm » dans le mandat. Manuel n'apparaît que si Hermès demande
avant chaque action (mesuré le 2026-09-30 : il ne demande que pour les commandes dangereuses). Le hors mandat vient
toujours à toi. Un refus est définitif ; le contrat dit à l'exécutant de continuer sans, mais Hermès lui répond
d'attendre l'utilisateur : il peut s'arrêter là (fait F9).

## Origine d'une demande
Chaque demande dit qui la pose : moteur, modèle de l'exécutant (« gemma via Hermès »), run, mode agentique, et
« remontée par l'arbitre » avec sa raison. Une demande posée pendant une conversation en modification porte
« Conversation avec Sonnet ». Hors mandat : Refuser (le run continue sans, bouton mis en avant) ou Élargir le
mandat (le run s'arrête, un brief élargi attend ta validation dans Commandes, volet des briefs).
Réseau : une demande « network » propose d'autoriser cet hôte (**Touch ID**) ou de refuser ; le run continue dans les deux cas, la règle ne s'ouvre que pour ce run et rien n'est relancé.

## Arbitre
Sonnet 5.5, appelé seulement pour une demande « confirm » dans le mandat, en Accepter les diffs ou Auto. Il
approuve, refuse ou te remonte la demande, jamais plus de 10 fois par run ; sans réponse en 120 s, ou sans
quota, la demande vient à toi. Chaque décision est au journal (arbiter.decided), donc dans la frise du run.

## Mini-bots Haiku
Haiku 4.5 écrit une note de diagnostic quand le chien de garde arrête un run, quand verify échoue ou quand une
demande attend ; il résume aussi le journal pour le relecteur. Cinq appels par run au plus. Il ne décide rien.
Tant que tu n'as pas jugé ses résumés (fait F11), ils portent « non validé » et le relecteur lit aussi le journal brut.

## Dialogue en direct
Dans le détail d'un run : deux terminaux en lecture seule, Claude à gauche, Hermès à droite. Les secrets y sont
masqués. Remonter suspend le défilement, redescendre en bas le reprend. Les mêmes lignes dans un vrai terminal :
agentos tail <run> --claude (ou --hermes).

## Ménage
Runs ▸ Ménage… : Haiku commente la liste des worktrees et dossiers temporaires des runs finis, jamais ceux d'un run
vivant ni en attente de promotion. Tu relis la liste, rien n'est touché. « Appliquer » (**Touch ID**) archive le diff
de chaque worktree en patch dans le dossier du run, retire le worktree (les environnements virtuels et les caches
partent avec lui) et déplace les autres fichiers ignorés et les dossiers tmp dans _a-trier. Aucune branche n'est
supprimée. Une proposition ne s'applique qu'une fois.
