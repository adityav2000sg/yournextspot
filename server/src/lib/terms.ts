/**
 * Chili's own terms, at /terms. They go up only once Boss has read them and the app that does what they say is out:
 * TERMS_FROM in Railway puts them up. Until it's set, /terms opens Apple's standard licence, so the app can link here already.
 */
export const APPLE_LICENCE = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
export const termsFrom = (): string | null => process.env.TERMS_FROM?.trim() || null;

/** The date on the page. It changes with the words below, and they change only with Boss's yes. */
export const TERMS_UPDATED = "31 December 2026";

/** `to` is where to write to us, already a link. */
export const termsBody = (to: string) => `<p>Chili is where you keep the restaurants, cafés and bars you've been to, and share them with friends if you want to. By using it, you agree to what's on this page. It's an agreement between you and Aditya Vaidya, who runs Chili ("we" and "us" below), and not with Apple. If you don't agree, please don't use Chili. You can write to us at ${to}.</p>
<h2>Who can use Chili</h2>
<p>You need to be at least 16, or older where the law where you live sets a higher age. If the law where you live says you need a parent's or guardian's permission to use an app like this, ask them first. Your account is yours alone, so don't use somebody else's name or photo to pretend to be them.</p>
<h2>What's yours</h2>
<p>Everything you log, write and photograph stays yours. You let us store, copy, resize, translate and show it, anywhere in the world and for free, only so that Chili can work and only to the people you choose. That ends when you delete it or your account, apart from backups for up to 30 days, what friends already have on a visit or in a chat you shared, and the reports described below. You can download it or delete your account at any time, in Profile.</p>
<p>You're responsible for what you add and write. Only add photos and words you have the right to share.</p>
<p>Chili's name, logo, design and code stay ours.</p>
<h2>What isn't allowed</h2>
<p>Don't use Chili to:</p>
<ul>
<li>do or plan anything illegal</li>
<li>share anything sexual about anyone under 18, or try to get close to a child in order to harm them</li>
<li>threaten, bully, stalk or control somebody, or watch where they go</li>
<li>attack people for their race, religion, sex, sexuality, gender identity, disability or where they're from</li>
<li>share private or intimate pictures of somebody without their yes, or send anybody sexual pictures they didn't ask for</li>
<li>encourage suicide, self-harm or an eating disorder</li>
<li>support terrorism</li>
<li>sell drugs, weapons or people's services for sex</li>
<li>trick people out of money, or post ratings somebody paid you for without saying so</li>
<li>send spam, copy Chili's data in bulk, or try to break it</li>
</ul>
<h2>How we protect people</h2>
<ul>
<li><b>Only friends, and crews you've joined, can write to you.</b> A chat is either between two people who have both said yes to being friends, or inside a crew. A crew can include people who aren't your friends, because anyone in it can add a friend or pass on its link. Being in a crew doesn't put you in its chat: we tell you that it's there, but you don't see its messages until you join it yourself, and you can leave whenever you like. Whoever started a crew can take people out. There are no pictures in chats. Chats aren't open in every country. You can change a message for 15 minutes, or take it back at any time. People in the chat see when you've read something, unless you turn that off.</li>
<li><b>You choose who sees what.</b> You can keep a visit to yourself, hide all your visits, or mute or block anybody. If you block someone, neither of you sees the other.</li>
<li><b>A word filter</b> checks comments, messages and the names of crews and shared lists as you send them. It compares them with a list of slurs and abusive phrases, and refuses the ones that match. It can't understand meaning, so it misses some things and sometimes stops harmless ones. If it stops something it shouldn't, write to us.</li>
<li><b>Reports go to a person.</b> We act on illegal content once we know about it, and look first at anything that could put a child or somebody's life at risk.</li>
<li><b>Children.</b> We remove anything we find that sexually exploits a child and ban the account. Where the law asks us to, or somebody may be in danger, we tell the authorities.</li>
<li><b>Terrorism.</b> We remove accounts we find that are run by or for a terrorist organisation banned in the UK, and content that supports one.</li>
<li><b>Harmful but legal things</b>, such as posts that encourage self-harm or bully somebody, can be removed too, because people under 18 may use Chili.</li>
</ul>
<p>We don't check everything people share before others see it, and we can't promise to find or stop everything. If something is false, hurtful or uses your photo or words without permission, tell us: once we know, we look at it and take it down if it breaks these terms or the law. That goes for people and for places, on Chili or not. As far as the law allows, we aren't responsible for something nobody has told us about. What people write and post is theirs, not ours, and it doesn't mean we agree with it.</p>
<h2>How to report something</h2>
<p>Press and hold a visit, comment or message and choose Report. For a person, open their profile, tap the three dots and choose Report. For a crew, open it, tap the three dots and choose Report crew: its name, who is in it and its latest messages then go to the person who deals with reports. If you think it breaks the law, choose "This is illegal". You can also email us, with or without an account.</p>
<p>We never tell anybody who reported them. The person at Chili who deals with reports can see who sent each one. A post or comment you report is hidden from everyone but the person who wrote it straight away. We aim to look at every report within 24 to 48 hours. If we decide it's fine, it comes back.</p>
<p>If somebody is in danger right now, call the emergency services first. Chili isn't one, and nobody watches it around the clock.</p>
<h2>What happens next</h2>
<p>We can remove something, limit what an account can do, or ban it, when we reasonably believe that it breaks these terms or the law, could hurt somebody, or could put Chili at legal risk. We try to do what fits: one rude comment is usually removed, while a threat or anything that harms a child means a ban straight away.</p>
<p>A banned account can't be seen by anybody, can't see its friends, and can't write to or share with anyone. The person keeps their own places. They can still log, download everything, and delete their account.</p>
<p>We normally tell you in the app what we removed and why. We leave that out when telling you could put somebody at risk, get in the way of the police, or break the law.</p>
<h2>If you think we got it wrong</h2>
<p>Write to us and say why. A person looks at it again, and we aim to write back within 7 days. If we were wrong about a ban, we lift it. If we were wrong about something we deleted, we say so. We can't bring a deleted comment, message or visit back yet, so you'd need to add it again.</p>
<p>You can also write to us if you think we don't follow these terms, or that we didn't act on your report. If you're in the UK, you have the right to bring a claim for breach of contract if we take down or restrict something of yours, or suspend or ban you, in a way that breaks these terms.</p>
<h2>Reports we keep</h2>
<p>A report stays after an account is deleted, so that something harmful isn't forgotten. It doesn't keep the name of the person who made it. What they wrote on it is deleted once we've dealt with it. One year after we've dealt with it, the whole report is deleted.</p>
<h2>Chili Pro</h2>
<p>Chili Pro is optional. The app shows the price and any free time before you buy. Apple takes every payment, and we never see your card. The price is the one Apple shows you, and a subscription renews until you cancel it in your Apple account, at least 24 hours before it ends. Apple handles refunds, under its own rules. If you stop, everything you've logged stays. What Pro includes can change over time.</p>
<h2>Places, bookings and bills</h2>
<p>Chili helps you remember and choose. It isn't advice. Picks, ratings, opening times, prices, menus and maps can be wrong or out of date, so check with the place before you go.</p>
<p><b>Never rely on Chili for allergies, diets or anything about your health.</b> Ask the place every time. If you drink, follow the law where you are, and never drink and drive.</p>
<p>When Chili opens a booking page, a map, a video or any other site, you're dealing with that company, under its own terms, not with us. We don't own or control the places or those sites.</p>
<p>A bill split is only a sum, worked out from what people typed in. Check it before you pay. Chili doesn't move or hold any money, and what friends owe each other is between them. So are the plans you make: be as careful about meeting people as you would be anywhere else.</p>
<h2>What we're responsible for, and what we aren't</h2>
<p>Chili is run by one person, and most of it is free. We give it to you as it is and when it's available. We don't promise that it will always work, be free of mistakes, or suit what you need it for. You use it at your own risk.</p>
<p>Each numbered point below stands by itself. If the law where you live doesn't allow one of them, the others still count.</p>
<p><b>1. We owe you nothing.</b> As far as the law allows, we aren't responsible for any loss or harm that comes from using Chili or not being able to use it, and nobody can claim money from us for it.</p>
<p><b>2. Things that aren't ours.</b> We aren't responsible for what other people write, share or do, for what happens at a place or when you meet somebody, for food, drink or allergies, for wrong opening times, prices, menus or maps, for bills between friends, or for other companies' apps, sites, bookings and payments.</p>
<p><b>3. Loss nobody could expect.</b> We aren't responsible for loss that neither of us could reasonably have expected, for lost profit, business or reputation, or for loss you could have avoided, for example by downloading your places from time to time.</p>
<p><b>4. If you use Chili for free,</b> you haven't paid us anything, and we don't owe you any money.</p>
<p><b>5. If you pay for Chili Pro,</b> the most you can claim from us, for everything together, is what you paid for Chili Pro in the 12 months before it happened. If the law sets a lower amount, it's that. Refunds come from Apple, under its rules.</p>
<p><b>6. If you live in the UK or the European Union,</b> point 1 doesn't apply to you. Instead, we're only responsible for loss you could reasonably expect to follow from us breaking these terms or not taking reasonable care, and points 2 to 5 apply as far as your law allows.</p>
<p><b>7. What no terms can take away.</b> We don't limit responsibility for death or injury caused by our negligence, for fraud or serious wrongdoing on purpose, or for anything else the law says can't be limited. You keep the consumer rights the law gives you where you live.</p>
<p>These points also protect everybody who helps run Chili.</p>
<h2>If you break these terms</h2>
<p>If somebody makes a claim against us, or we lose money, because you broke these terms or the law, you're responsible for that loss as far as the law allows, except for the part that was our fault.</p>
<h2>If something goes wrong between us</h2>
<p><b>Write to us first,</b> and give us 30 days to put it right.</p>
<p><b>Singapore law applies to these terms,</b> and claims are dealt with only in Singapore, in the Small Claims Tribunals whenever they can take the case and otherwise in the courts.</p>
<p><b>Claims have a time limit.</b> Where the law allows it, a claim has to be made within one year of the day you knew, or should have known, about the problem. After that it's too late.</p>
<p><b>Claims are personal.</b> Where the law allows it, you can only claim for yourself, not as part of a group or for somebody else.</p>
<p>If you're a consumer and the law where you live lets you use its own courts and protection, you still can.</p>
<h2>Changes</h2>
<p>We can change, pause or stop Chili or any part of it. If we ever close it, we'll try to tell you early enough to download your places.</p>
<p>We can change these terms too. If a change matters, we tell you in the app before it starts, unless the law or somebody's safety means it can't wait. If you go on using Chili after that, you accept it. If you don't agree, you can download your places and delete your account.</p>
<h2>The small print</h2>
<p>We can pass this agreement to a company that takes over running Chili, and your rights stay the same. You can't pass your side to somebody else. If one part of these terms turns out not to count, the rest still does. If we don't act on something straight away, we can still act on it later. Apple's standard licence for apps applies as well: if the two say different things, this page comes first, and the limits in Apple's licence still protect us as far as the law allows.</p>`;
