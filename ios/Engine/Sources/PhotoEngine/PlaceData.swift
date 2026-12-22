/// Tabelle generate da archphotos/placenames.py (stessi dati dell'app per Android).
enum PlaceData {
    struct Country { let cc: String, name: String, lat: Double, lon: Double, aliases: [String] }
    struct Area { let key: String, name: String, lat: Double, lon: Double, cc: String, level: String }

    static let countries: [Country] = countryRows.split(separator: "\n").map { row in
        let f = row.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return Country(cc: f[0], name: f[1], lat: Double(f[2])!, lon: Double(f[3])!, aliases: f[4].split(separator: ",").map(String.init))
    }
    static let areas: [Area] = areaRows.split(separator: "\n").map { row in
        let f = row.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return Area(key: f[0], name: f[1], lat: Double(f[2])!, lon: Double(f[3])!, cc: f[4], level: f[5])
    }
    static let countryByCode = Dictionary(countries.map { ($0.cc, $0) }, uniquingKeysWith: { $1 })
    static let countryByAlias = Dictionary(countries.flatMap { c in c.aliases.map { ($0, c) } }, uniquingKeysWith: { $1 })
    static let areaByKey = Dictionary(areas.map { ($0.key, $0) }, uniquingKeysWith: { $1 })
    /// parole comuni che sono anche nomi di paesi: da sole non indicano un luogo
    static let common = Set(commonWords.split(whereSeparator: \.isWhitespace).map(String.init))
    static let italianNames = Set(italianRows.split(separator: "|").map(String.init))

    private static let countryRows = """
    IT|Italia|42.8|12.5|italia,italy
    FR|Francia|46.6|2.4|francia,france
    ES|Spagna|40.2|-3.6|spagna,spain,espana
    PT|Portogallo|39.6|-8.0|portogallo,portugal
    DE|Germania|51.1|10.4|germania,germany,deutschland
    AT|Austria|47.6|14.1|austria,osterreich
    CH|Svizzera|46.8|8.2|svizzera,switzerland,schweiz,suisse
    GB|Regno Unito|54.0|-2.5|regno unito,inghilterra,england,scozia,scotland,united kingdom,gran bretagna
    IE|Irlanda|53.2|-8.2|irlanda,ireland
    NL|Paesi Bassi|52.2|5.5|olanda,paesi bassi,netherlands,holland
    BE|Belgio|50.6|4.6|belgio,belgium
    LU|Lussemburgo|49.8|6.1|lussemburgo,luxembourg
    DK|Danimarca|56.0|10.0|danimarca,denmark
    NO|Norvegia|61.5|9.0|norvegia,norway
    SE|Svezia|62.0|15.0|svezia,sweden
    FI|Finlandia|63.0|26.0|finlandia,finland
    IS|Islanda|64.9|-18.6|islanda,iceland
    PL|Polonia|52.0|19.4|polonia,poland
    CZ|Repubblica Ceca|49.8|15.5|repubblica ceca,czechia,czech republic
    SK|Slovacchia|48.7|19.7|slovacchia,slovakia
    HU|Ungheria|47.2|19.4|ungheria,hungary
    SI|Slovenia|46.1|14.8|slovenia
    HR|Croazia|45.1|15.2|croazia,croatia,hrvatska
    BA|Bosnia ed Erzegovina|44.2|17.8|bosnia
    ME|Montenegro|42.8|19.3|montenegro
    AL|Albania|41.1|20.1|albania
    RS|Serbia|44.0|20.9|serbia
    GR|Grecia|39.3|22.0|grecia,greece
    MT|Malta|35.9|14.4|malta
    CY|Cipro|35.0|33.2|cipro,cyprus
    RO|Romania|45.9|25.0|romania
    BG|Bulgaria|42.7|25.3|bulgaria
    TR|Turchia|39.0|35.2|turchia,turkey
    RU|Russia|61.5|96.0|russia
    UA|Ucraina|49.0|31.4|ucraina,ukraine
    EE|Estonia|58.7|25.5|estonia
    LV|Lettonia|56.9|24.6|lettonia,latvia
    LT|Lituania|55.3|23.9|lituania,lithuania
    SM|San Marino|43.94|12.46|san marino
    VA|Città del Vaticano|41.903|12.453|vaticano,vatican
    MC|Principato di Monaco|43.74|7.42|principato di monaco
    US|Stati Uniti|39.8|-98.6|stati uniti,usa,america,united states
    CA|Canada|56.1|-106.3|canada
    MX|Messico|23.6|-102.5|messico,mexico
    CU|Cuba|21.5|-79.5|cuba
    DO|Repubblica Dominicana|18.7|-70.2|repubblica dominicana,santo domingo
    BR|Brasile|-10.8|-52.9|brasile,brazil
    AR|Argentina|-38.4|-63.6|argentina
    CL|Cile|-35.7|-71.5|cile,chile
    PE|Perù|-9.2|-75.0|peru
    CO|Colombia|4.6|-74.3|colombia
    CR|Costa Rica|9.7|-83.8|costa rica
    EG|Egitto|26.8|30.8|egitto,egypt
    MA|Marocco|31.8|-7.1|marocco,morocco
    TN|Tunisia|34.0|9.5|tunisia
    KE|Kenya|0.0|37.9|kenya
    TZ|Tanzania|-6.4|34.9|tanzania,zanzibar
    ZA|Sudafrica|-30.6|22.9|sudafrica,south africa
    MU|Mauritius|-20.3|57.6|mauritius
    SC|Seychelles|-4.7|55.5|seychelles
    MG|Madagascar|-18.8|46.9|madagascar
    MV|Maldive|3.2|73.2|maldive,maldives
    AE|Emirati Arabi Uniti|23.4|53.8|emirati,emirati arabi
    IL|Israele|31.0|34.9|israele,israel
    JO|Giordania|30.6|36.2|giordania,jordan
    IN|India|20.6|79.0|india
    LK|Sri Lanka|7.9|80.8|sri lanka
    TH|Thailandia|15.9|100.99|thailandia,tailandia,thailand
    VN|Vietnam|14.1|108.3|vietnam
    KH|Cambogia|12.6|104.99|cambogia,cambodia
    ID|Indonesia|-2.5|118.0|indonesia
    PH|Filippine|12.9|121.8|filippine,philippines
    CN|Cina|35.9|104.2|cina,china
    JP|Giappone|36.2|138.3|giappone,japan
    KR|Corea del Sud|35.9|127.8|corea,corea del sud,south korea
    AU|Australia|-25.3|133.8|australia
    NZ|Nuova Zelanda|-40.9|174.9|nuova zelanda,new zealand
    """

    private static let areaRows = """
    valle d aosta|Valle d'Aosta|45.74|7.43|IT|regione
    val d aosta|Valle d'Aosta|45.74|7.43|IT|regione
    piemonte|Piemonte|45.07|7.69|IT|regione
    lombardia|Lombardia|45.58|9.77|IT|regione
    liguria|Liguria|44.32|8.78|IT|regione
    trentino|Trentino|46.07|11.12|IT|regione
    trentino alto adige|Trentino-Alto Adige|46.43|11.17|IT|regione
    alto adige|Alto Adige|46.62|11.33|IT|regione
    sudtirol|Alto Adige|46.62|11.33|IT|regione
    veneto|Veneto|45.66|11.88|IT|regione
    friuli|Friuli-Venezia Giulia|46.07|13.23|IT|regione
    friuli venezia giulia|Friuli-Venezia Giulia|46.07|13.23|IT|regione
    emilia romagna|Emilia-Romagna|44.53|11.02|IT|regione
    romagna|Romagna|44.2|12.1|IT|zona
    toscana|Toscana|43.45|11.13|IT|regione
    umbria|Umbria|42.96|12.49|IT|regione
    marche|Marche|43.35|13.13|IT|regione
    lazio|Lazio|41.98|12.77|IT|regione
    abruzzo|Abruzzo|42.23|13.85|IT|regione
    molise|Molise|41.67|14.55|IT|regione
    campania|Campania|40.86|14.84|IT|regione
    puglia|Puglia|41.0|16.6|IT|regione
    salento|Salento|40.2|18.2|IT|zona
    basilicata|Basilicata|40.5|16.08|IT|regione
    calabria|Calabria|39.06|16.52|IT|regione
    sicilia|Sicilia|37.6|14.15|IT|regione
    sardegna|Sardegna|40.12|9.01|IT|regione
    dolomiti|Dolomiti|46.41|11.84|IT|zona
    cinque terre|Cinque Terre|44.12|9.71|IT|zona
    5 terre|Cinque Terre|44.12|9.71|IT|zona
    costiera amalfitana|Costiera Amalfitana|40.63|14.6|IT|zona
    costa smeralda|Costa Smeralda|41.1|9.53|IT|zona
    langhe|Langhe|44.6|8.0|IT|zona
    chianti|Chianti|43.5|11.3|IT|zona
    val d orcia|Val d'Orcia|43.07|11.6|IT|zona
    maremma|Maremma|42.6|11.2|IT|zona
    cilento|Cilento|40.25|15.15|IT|zona
    gargano|Gargano|41.8|15.9|IT|zona
    lago di garda|Lago di Garda|45.63|10.67|IT|zona
    garda|Lago di Garda|45.63|10.67|IT|zona
    lago di como|Lago di Como|46.0|9.27|IT|zona
    lago maggiore|Lago Maggiore|45.95|8.63|IT|zona
    lago d iseo|Lago d'Iseo|45.72|10.07|IT|zona
    lago di iseo|Lago d'Iseo|45.72|10.07|IT|zona
    lago trasimeno|Lago Trasimeno|43.13|12.1|IT|zona
    isola d elba|Isola d'Elba|42.78|10.27|IT|zona
    elba|Isola d'Elba|42.78|10.27|IT|zona
    eolie|Isole Eolie|38.53|14.9|IT|zona
    isole eolie|Isole Eolie|38.53|14.9|IT|zona
    egadi|Isole Egadi|37.96|12.2|IT|zona
    etna|Etna|37.75|14.99|IT|zona
    vesuvio|Vesuvio|40.82|14.43|IT|zona
    capri|Capri|40.55|14.24|IT|zona
    ischia|Ischia|40.73|13.9|IT|zona
    monte bianco|Monte Bianco|45.83|6.86|IT|zona
    gran paradiso|Gran Paradiso|45.52|7.27|IT|zona
    val gardena|Val Gardena|46.56|11.72|IT|zona
    val di fassa|Val di Fassa|46.45|11.75|IT|zona
    valtellina|Valtellina|46.17|9.87|IT|zona
    costa azzurra|Costa Azzurra|43.6|7.1|FR|zona
    provenza|Provenza|43.9|5.3|FR|regione
    bretagna|Bretagna|48.2|-2.9|FR|regione
    normandia|Normandia|49.1|0.0|FR|regione
    corsica|Corsica|42.15|9.1|FR|regione
    alsazia|Alsazia|48.3|7.4|FR|regione
    baviera|Baviera|48.8|11.5|DE|regione
    tirolo|Tirolo|47.25|11.4|AT|regione
    andalusia|Andalusia|37.5|-4.7|ES|regione
    catalogna|Catalogna|41.8|1.5|ES|regione
    baleari|Isole Baleari|39.6|2.9|ES|zona
    maiorca|Maiorca|39.6|2.95|ES|zona
    minorca|Minorca|39.95|4.1|ES|zona
    ibiza|Ibiza|38.98|1.43|ES|zona
    formentera|Formentera|38.7|1.45|ES|zona
    canarie|Isole Canarie|28.3|-15.6|ES|zona
    tenerife|Tenerife|28.29|-16.62|ES|zona
    lanzarote|Lanzarote|29.04|-13.63|ES|zona
    fuerteventura|Fuerteventura|28.36|-14.05|ES|zona
    madeira|Madeira|32.75|-16.97|PT|zona
    azzorre|Azzorre|37.8|-25.5|PT|zona
    algarve|Algarve|37.1|-8.2|PT|regione
    istria|Istria|45.2|13.9|HR|zona
    dalmazia|Dalmazia|43.5|16.4|HR|zona
    creta|Creta|35.24|24.9|GR|zona
    rodi|Rodi|36.2|28.0|GR|zona
    corfu|Corfù|39.6|19.9|GR|zona
    santorini|Santorini|36.4|25.43|GR|zona
    mykonos|Mykonos|37.45|25.35|GR|zona
    cicladi|Cicladi|37.0|25.2|GR|zona
    costa brava|Costa Brava|41.9|3.1|ES|zona
    scozia|Scozia|56.8|-4.2|GB|regione
    cornovaglia|Cornovaglia|50.4|-4.9|GB|regione
    monaco di baviera|Monaco di Baviera|48.137|11.575|DE|città
    lapponia|Lapponia|67.9|25.0|FI|regione
    cappadocia|Cappadocia|38.65|34.85|TR|regione
    sharm|Sharm el-Sheikh|27.91|34.33|EG|città
    sharm el sheikh|Sharm el-Sheikh|27.91|34.33|EG|città
    mar rosso|Mar Rosso|26.0|34.5|EG|zona
    bali|Bali|-8.4|115.19|ID|zona
    phuket|Phuket|7.88|98.39|TH|zona
    california|California|36.8|-119.4|US|regione
    florida|Florida|27.7|-81.7|US|regione
    hawaii|Hawaii|20.8|-156.3|US|regione
    new york|New York|40.7128|-74.006|US|città
    manhattan|Manhattan|40.78|-73.97|US|città
    patagonia|Patagonia|-44.0|-69.0|AR|regione
    polinesia|Polinesia francese|-17.68|-149.4|FR|zona
    caraibi|Caraibi|18.0|-72.0||zona
    """

    private static let commonWords = """
    foto photo photos pictures picture pics img image images dsc dscn dcim pxl mvimg vid video videos movie movies
    camera cam iphone android samsung pixel screenshot screenshots whatsapp telegram instagram facebook signal
    scan scansione scansioni copia copy backup export edit edited final nuova nuovo new old vecchie vecchio varie
    vario misc altro altri other others temp tmp download downloads desktop documenti documents archivio archive
    raw jpg vacanza vacanze viaggio viaggi holiday holidays trip travel tour gita gite weekend ponte estate
    inverno primavera autunno summer winter spring autumn natale capodanno pasqua ferragosto carnevale compleanno
    birthday matrimonio wedding battesimo comunione cresima laurea festa party cena pranzo colazione mare montagna
    lago fiume collina campagna citta centro casa home family famiglia amici friends bimbi bambini figli scuola
    lavoro ufficio office neve sci spiaggia beach sea mountain mountains lake river snow sole sun luna moon notte
    night alba tramonto sunset cielo sky fiori flowers giardino garden parco park chiesa church duomo castello
    castle museo museum ponte bridge porto port stazione station aeroporto airport hotel albergo campeggio camping
    festa sagra concerto concert stadio partita match gara race corsa maratona marathon bici bike moto auto car
    treno train nave ship barca boat bella bello belle belli buono buona grande piccolo piccola alto alta basso
    bassa nuovo vecchia santa santo san sant santi villa ville valle monte monti borgo porta torre torri isola
    isole marina lido costa riva rive prima primo seconda secondo terza terzo ultimo ultima parte part day giorno
    giorni sera mattina pomeriggio mamma papa nonna nonno nonni zia zio cugini sorella fratello marito moglie
    fidanzata fidanzato bimba bimbo marco luca paolo giulia sara anna maria laura chiara francesca giovanni andrea
    matteo alessandro lorenzo davide simone federico stefano roberto giuseppe antonio francesco elena martina
    alice sofia giorgia valentina silvia elisa marta michele riccardo pietro tommaso filippo leonardo gabriele
    emma aurora greta ginevra bruno rosa claudio vasco lino paola teresa viola asia vittoria adriano teo leo
    calcio piscina classe cane gatto dog cat cats dogs animali animals pets cibo food drink vino wine birra beer
    pizza gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre january
    february march april may june july august september october november december
    """

    private static let italianRows = "Roma|Milano|Napoli|Torino|Firenze|Venezia|Genova|Bologna|Palermo|Bari|Catania|Verona|Padova|Trieste|Brescia|Parigi|Londra|Berlino|Madrid|Lisbona|Vienna|Praga|Varsavia|Mosca|Atene|Bruxelles|Amsterdam|Copenaghen|Stoccolma|Oslo|Helsinki|Dublino|Edimburgo|Zurigo|Ginevra|Basilea|Losanna|Lione|Marsiglia|Nizza|Tolosa|Bordeaux|Strasburgo|Barcellona|Siviglia|Valencia|Granada|Monaco|Colonia|Francoforte|Amburgo|Stoccarda|Norimberga|Dresda|Lipsia|Salisburgo|Innsbruck|Lubiana|Zagabria|Spalato|Belgrado|Budapest|Bucarest|Sofia|Istanbul|Gerusalemme|Il Cairo|Tunisi|Algeri|Marrakech|Pechino|Shanghai|Tokyo|Kyoto|Seul|Nuova Delhi|Bombay|Bangkok|Singapore|Sydney|Melbourne|Città del Messico|Rio de Janeiro|San Paolo|Buenos Aires|Lima|Santiago|L'Avana|Montréal|Toronto|Vancouver|Boston|Chicago|Filadelfia|Washington|Los Angeles|San Francisco|Miami|New York|Nuova Orleans|Las Vegas|Anversa|Bruges|Gand|Rotterdam|L'Aia|Danzica|Cracovia"
}
