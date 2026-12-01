function bytes = header_bytes(file,n)
% Read at most n uncompressed bytes; never unpack image data to disk.
if endsWith(file,'.gz','IgnoreCase',true)
    stream = java.util.zip.GZIPInputStream(java.io.FileInputStream(file));
    cleanup = onCleanup(@() stream.close());
    channel = java.nio.channels.Channels.newChannel(stream);
    buffer = java.nio.ByteBuffer.allocate(n);
    while buffer.hasRemaining()
        if channel.read(buffer) < 0, break, end
    end
    bytes = reshape(typecast(int8(buffer.array()),'uint8'),1,[]);
    bytes = bytes(1:buffer.position());
else
    fid = fopen(file,'rb');
    if fid < 0, error('SeeCAT:read','Cannot read %s.',file); end
    cleanup = onCleanup(@() fclose(fid));
    bytes = fread(fid,n,'*uint8')';
end
end
