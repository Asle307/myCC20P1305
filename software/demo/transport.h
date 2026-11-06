#ifndef DEMO_TRANSPORT_H
#define DEMO_TRANSPORT_H

/* Link transports. Both return a connected descriptor or -1 with errno set. */

/* KV260: the CP2102 serial port, raw 8N1 at a standard baud rate, held exclusively. */
int demo_serial_open(const char *path, unsigned baud);

/* Laptop: an RFCOMM connection to the HC-05 (Bluetooth SPP). */
int demo_rfcomm_open(const char *address, unsigned channel, unsigned timeout_ms);

#endif
