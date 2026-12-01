function p = f_tail(f,df1,df2)
% Upper tail of F without subtracting a probability close to one.
p = betainc(df2 ./ (df2 + df1 .* max(f,0)),df2/2,df1/2);
p(isnan(f)) = NaN;
end
