/**
 * Dishes worth looking for in the country they come from, so a trip to Italy can follow the tiramisu you order in
 * Singapore and never sends you to ramen in Rome. Country code, then its dishes; other spellings after a slash, with
 * the name we show first. Matched on whole words, whatever the accents.
 */
export const HOME_DISHES = `
IT|tiramisu,cacio e pepe,carbonara,amatriciana,gricia,pizza,lasagne/lasagna,risotto,burrata,cannoli/cannolo,gnocchi,ragu/bolognese,gelato,arancini/arancino,focaccia,ravioli,vongole,osso buco/ossobuco,porchetta,panna cotta,truffle pasta/tartufo,affogato,negroni,aperol spritz/spritz,parmigiana,pesto,vitello tonnato,maritozzo/maritozzi
JP|ramen,sushi/omakase/nigiri,tonkatsu,udon,soba,takoyaki,okonomiyaki,tempura,yakitori,katsu curry,wagyu,unagi,onigiri,matcha,gyoza,donburi,yakiniku,karaage,mochi,tamago sando/katsu sando
FR|croissant,steak frites/steak frite,onion soup/soupe a l'oignon,duck confit/confit de canard,souffle,escargot/escargots,tartare/steak tartare,crepe/crepes,eclair,macaron/macarons,bouillabaisse,pain au chocolat,baguette,creme brulee,oysters,galette
ES|tapas,paella,jamon/iberico,tortilla/spanish omelette,churros,patatas bravas/bravas,pintxos,croquetas,gambas/gambas al ajillo,pulpo,burnt cheesecake/basque cheesecake,gazpacho
PT|pastel de nata/pasteis de nata/egg tart/nata,bacalhau,francesinha,bifana,grilled sardines/sardinhas,piri piri
GR|souvlaki,gyros,moussaka,spanakopita,saganaki,baklava
TR|doner/kebab,iskender,baklava,lahmacun,pide,turkish breakfast,manti,kunefe
LB|hummus,shawarma,falafel,manakish/manoushe,kibbeh,fattoush,tabbouleh,knafeh/kunafa
AE|shawarma,machboos/majboos,luqaimat,karak/karak chai,manakish/manoushe,kunafa/knafeh,mixed grill
IL|hummus,shakshuka,falafel,sabich
MA|tagine,couscous,pastilla,mint tea
IN|biryani,butter chicken,dosa,vada pav,pani puri/golgappa,chole bhature,dal makhani,kebab/kebabs,pav bhaji,thali,masala chai,naan,paneer tikka,idli
TH|pad thai,green curry,khao soi,tom yum,som tam/papaya salad,mango sticky rice,boat noodles,pad kra pao/basil pork,massaman
VN|pho,banh mi,bun cha,cao lau,egg coffee,bun bo hue,spring rolls
SG|chicken rice,laksa,chilli crab/chili crab,char kway teow,kaya toast,satay,bak kut teh,hokkien mee,roti prata/prata,fish head curry,bak chor mee
MY|nasi lemak,laksa,char kway teow,roti canai,satay,rendang,nasi kandar,cendol
ID|nasi goreng,rendang,satay/sate,babi guling,bakso,gado gado
HK|dim sum,roast goose,char siu,egg tart/egg tarts,wonton noodles,milk tea,pineapple bun,claypot rice
TW|beef noodle soup/beef noodles,xiao long bao/soup dumplings,bubble tea/boba,gua bao,lu rou fan,fried chicken cutlet
CN|peking duck,xiao long bao/soup dumplings,mapo tofu,hotpot/hot pot,dan dan noodles/dandan,dumplings,biang biang
KR|korean bbq/samgyeopsal,bibimbap,fried chicken/korean fried chicken,tteokbokki,kimchi jjigae,naengmyeon,bingsu,gimbap/kimbap,bulgogi
MX|tacos/taco,al pastor,mole,ceviche,birria,churros,tamales,elote,mezcal,margarita
PE|ceviche,lomo saltado,pisco sour,anticuchos,causa
AR|steak/asado,empanadas/empanada,milanesa,choripan,malbec
BR|feijoada,picanha,pao de queijo,caipirinha,acai,coxinha
US|burger/cheeseburger/smash burger,bbq brisket/brisket,fried chicken,lobster roll,bagel/bagels,cheesecake,pancakes,buffalo wings,mac and cheese,ribs,new york slice/pizza
GB|fish and chips,sunday roast,full english/english breakfast,scotch egg,sticky toffee pudding,beef wellington,afternoon tea/scones,pie and mash,salt beef bagel
IE|guinness,irish stew,soda bread
DE|schnitzel,currywurst,pretzel,bratwurst,doner/kebab
AT|schnitzel/wiener schnitzel,sachertorte,apple strudel/apfelstrudel,tafelspitz
BE|moules frites/mussels,waffle/waffles,frites
NL|stroopwafel,bitterballen,rijsttafel,apple pie
DK|smorrebrod,cinnamon bun/kanelsnegl,cardamom bun
SE|cinnamon bun/kanelbulle,cardamom bun,meatballs
PL|pierogi,zurek,bigos,paczki
AU|flat white,smashed avo/avocado toast,lamington,meat pie,barramundi
NZ|flat white,meat pie,green lipped mussels,pavlova
LK|hoppers/egg hopper,kottu,crab curry
ZA|braai,bunny chow,biltong
ET|injera,doro wat,tibs
GE|khachapuri,khinkali
`;
