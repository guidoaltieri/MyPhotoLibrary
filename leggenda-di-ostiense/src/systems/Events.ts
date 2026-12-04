import Phaser from 'phaser';
/** bus di eventi globale tra scene e sistemi */
export const bus = new Phaser.Events.EventEmitter();
